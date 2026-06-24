//+------------------------------------------------------------------+
//|                                                 TradeManager.mqh  |
//|        Sequences partial-close, break-even and trailing into one  |
//|        decision per evaluation, enforcing the SL ratchet.        |
//|                                                                   |
//|  The ratchet is the key safety property: break-even and trailing  |
//|  both feed a single 'desired stop', and the stop is only ever     |
//|  moved if the result is a protective IMPROVEMENT and a valid stop.|
//|  The stop can never loosen -- not on a pullback, not from any     |
//|  combination of the two rules. That is what stops the three       |
//|  features fighting each other.                                    |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRADEMANAGER_MQH
#define INSTITUTIONALEA_TRADEMANAGER_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>
#include <InstitutionalEA/TradeManagement/PartialClose.mqh>
#include <InstitutionalEA/TradeManagement/BreakEven.mqh>
#include <InstitutionalEA/TradeManagement/TrailingStop.mqh>
#include <InstitutionalEA/TradeManagement/StructureTrail.mqh>
#include <InstitutionalEA/TradeManagement/ProfitLock.mqh>
#include <InstitutionalEA/Config/Inputs.mqh>

class CTradeManager
{
private:
   bool   m_usePartial, m_useBE, m_useTrail;
   double m_partialAtR, m_partialPct;
   double m_beAtR;
   int    m_beBufferPts;
   double m_trailStartR, m_trailAtrMult;
   ENUM_TRAIL_MODE m_trailMode;
   int    m_swingStrength, m_swingLookback, m_structBufferPts;
   bool   m_useProfitLock;
   double m_profitLockTriggerR, m_profitLockKeepPct;

public:
   CTradeManager() { InitParams(); }

   //--- use Inp* values
   void InitParams()
   {
      m_usePartial   = InpUsePartialClose;
      m_partialAtR   = InpPartialAtR;
      m_partialPct   = InpPartialClosePct;
      m_useBE        = InpUseBreakEven;
      m_beAtR        = InpBreakEvenAtR;
      m_beBufferPts  = InpBreakEvenBufferPoints;
      m_useTrail     = InpUseTrailing;
      m_trailStartR  = InpTrailStartR;
      m_trailAtrMult = InpTrailATRMult;
      m_trailMode      = InpTrailMode;
      m_swingStrength  = InpSwingStrength;
      m_swingLookback  = InpSwingLookbackBars;
      m_structBufferPts = InpStructureBufferPoints;
      m_useProfitLock      = InpUseProfitLock;
      m_profitLockTriggerR = InpProfitLockTriggerR;
      m_profitLockKeepPct  = InpProfitLockKeepPct;
   }

   //--- explicit values for testing
   void InitParamsEx(const bool usePartial, const double partialAtR, const double partialPct,
                     const bool useBE, const double beAtR, const int beBufferPts,
                     const bool useTrail, const double trailStartR, const double trailAtrMult,
                     const ENUM_TRAIL_MODE trailMode = TRAIL_ATR,
                     const int swingStrength = 3, const int swingLookback = 60,
                     const int structBufferPts = 50,
                     const bool useProfitLock = false, const double profitLockTriggerR = 0.3,
                     const double profitLockKeepPct = 75.0)
   {
      m_usePartial   = usePartial;
      m_partialAtR   = partialAtR;
      m_partialPct   = partialPct;
      m_useBE        = useBE;
      m_beAtR        = beAtR;
      m_beBufferPts  = beBufferPts;
      m_useTrail     = useTrail;
      m_trailStartR  = trailStartR;
      m_trailAtrMult = trailAtrMult;
      m_trailMode      = trailMode;
      m_swingStrength  = swingStrength;
      m_swingLookback  = swingLookback;
      m_structBufferPts = structBufferPts;
      m_useProfitLock      = useProfitLock;
      m_profitLockTriggerR = profitLockTriggerR;
      m_profitLockKeepPct  = profitLockKeepPct;
   }

   STradeAction Evaluate(const STradeContext &c)
   {
      STradeAction a;
      a.modifySL     = false;
      a.newSL        = c.currentSL;
      a.closePortion = false;
      a.closeVolume  = 0.0;
      a.reason       = "";

      // --- partial close (independent of the stop) ---
      if(m_usePartial)
      {
         const double v = CPartialClose::Decide(c, m_partialAtR, m_partialPct);
         if(v > 0.0)
         {
            a.closePortion = true;
            a.closeVolume  = v;
            a.reason      += "partial; ";
         }
      }

      // --- stop ratchet: start from current, accept only improvements ---
      double desired = c.currentSL;
      const double bufferPrice = m_beBufferPts * c.point;

      if(m_useBE)
      {
         const double be = CBreakEven::DesiredSL(c, m_beAtR, bufferPrice);
         if(IsImprovement(c.type, be, desired) && IsValidStop(c.type, be, c.currentPrice))
         {
            desired   = TighterSL(c.type, desired, be);
            a.reason += "BE; ";
         }
      }

      if(m_useTrail && ProfitR(c) >= m_trailStartR)
      {
         // ATR trail candidate
         if(m_trailMode == TRAIL_ATR || m_trailMode == TRAIL_BOTH)
         {
            const double tr = CTrailingStop::DesiredSL(c, m_trailStartR, m_trailAtrMult);
            if(IsImprovement(c.type, tr, desired) && IsValidStop(c.type, tr, c.currentPrice))
            {
               desired   = TighterSL(c.type, desired, tr);
               a.reason += "atr-trail; ";
            }
         }
         // support/resistance (swing-structure) trail candidate
         if(m_trailMode == TRAIL_STRUCTURE || m_trailMode == TRAIL_BOTH)
         {
            const double structBuffer = m_structBufferPts * c.point;
            const double st = CStructureTrail::DesiredSL(c, m_swingStrength, m_swingLookback, structBuffer);
            if(IsImprovement(c.type, st, desired) && IsValidStop(c.type, st, c.currentPrice))
            {
               desired   = TighterSL(c.type, desired, st);
               a.reason += "struct-trail; ";
            }
         }
      }

      // --- second-stage profit-lock (own trigger, may act below 1R) ---
      if(m_useProfitLock)
      {
         const double pl = CProfitLock::DesiredSL(c, m_profitLockTriggerR,
                                                  m_profitLockKeepPct / 100.0);
         if(IsImprovement(c.type, pl, desired) && IsValidStop(c.type, pl, c.currentPrice))
         {
            desired   = TighterSL(c.type, desired, pl);
            a.reason += "profit-lock; ";
         }
      }

      if(IsImprovement(c.type, desired, c.currentSL))
      {
         a.modifySL = true;
         a.newSL    = desired;
      }

      if(a.reason == "") a.reason = "none";
      return a;
   }
};

#endif // INSTITUTIONALEA_TRADEMANAGER_MQH
