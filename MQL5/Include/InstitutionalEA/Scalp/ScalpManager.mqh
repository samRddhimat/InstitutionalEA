//+------------------------------------------------------------------+
//| ScalpManager.mqh                                                   |
//| InstitutionalEA - Scalp lane orchestrator (S4)                    |
//| REBUILT v1.7.0 to use STradeContext/STradeAction (TradeTypes.mqh)  |
//| for the manage-path, and the project's +1/-1 'type' convention      |
//| throughout instead of a separate bool isLong - consistent with      |
//| how the trend/range lane already represents direction.              |
//|                                                                    |
//| Mirrors the role TradeManager plays for the trend/range lane, but  |
//| scoped to the scalp lane only. Sequences, per tick:                |
//|   1. Feed current price into the breakout-range builder.           |
//|   2. If no scalp position is open: evaluate S3 breakout signal,    |
//|      and if one fires, request sizing + execution.                 |
//|   3. If a scalp position IS open: run S2 exit evaluation via        |
//|      CScalpExits, which returns an STradeAction - the SAME shape    |
//|      trend/range exits already use, so the caller's existing        |
//|      "apply an STradeAction" code can be reused for scalp tickets.  |
//|                                                                    |
//| IMPORTANT - integration boundary:                                  |
//|   This class does NOT call OrderSend/PositionModify directly. It   |
//|   returns intent structs (ScalpEntryRequest for new entries,        |
//|   STradeAction for managing existing ones) that                     |
//|   InstitutionalEA.mq5's OnTick wires to the existing OrderExecutor,  |
//|   exactly as TradeManager's decisions are wired today.              |
//|                                                                    |
//|   It also does NOT decide position sizing itself. Sizing now lives   |
//|   in the standalone ScalpSizing.mqh (rebuilt - see CHANGELOG.md),     |
//|   which the caller invokes directly with the entry/SL prices from     |
//|   a ScalpEntryRequest, plus combined cross-lane exposure from          |
//|   ExposureTracker.GetCombinedSymbolExposure(). This is what makes      |
//|   "first-come-first-served" work: if trend/range already consumed     |
//|   available risk capacity this tick, ScalpSizing returns 0 lots and    |
//|   the scalp signal is silently skipped (re-evaluated fresh next        |
//|   tick, not queued/retried).                                          |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SCALP_MANAGER_MQH
#define INSTITUTIONALEA_SCALP_MANAGER_MQH

#include "ScalpTypes.mqh"
#include "ScalpBreakoutSignal.mqh"
#include "ScalpExits.mqh"
#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

//+------------------------------------------------------------------+
//| Returned when ScalpManager wants a NEW position opened.           |
//+------------------------------------------------------------------+
struct ScalpEntryRequest
{
   bool    hasRequest;
   int     type;            // +1 long, -1 short (TradeTypes.mqh convention)
   double  entryPriceRef;   // reference price (ask for long, bid for short) at signal time
   double  stopLossPrice;   // computed from range edge (see EvaluateEntry)
   double  takeProfitPrice;
   long    magicNumber;     // InpScalpMagicBase + session offset, kept distinct per session
   string  comment;         // e.g. "InstitutionalEA|SCALP|LDN"
   ENUM_SCALP_SESSION session;

   void Clear()
   {
      hasRequest      = false;
      type            = 0;
      entryPriceRef   = 0.0;
      stopLossPrice   = 0.0;
      takeProfitPrice = 0.0;
      magicNumber     = 0;
      comment         = "";
      session         = SCALP_SESSION_NONE;
   }
};

//+------------------------------------------------------------------+
//| CScalpManager                                                      |
//+------------------------------------------------------------------+
class CScalpManager
{
private:
   CScalpBreakoutSignal m_signal;
   CScalpExits          m_exits;
   long                 m_magicBase;  // matches InpScalpMagicBase's type (long)
   double               m_rangeBufferPoints; // small buffer beyond range edge for SL placement
   double               m_takeProfitR;       // InpScalpTakeProfitR (used to compute TP at entry time)

public:
   void Init(const bool enableLondon, const bool enableNewYork,
             const int londonHour, const int londonMinute,
             const int newYorkHour, const int newYorkMinute,
             const int rangeMinutes,
             const double takeProfitR, const int timeStopMinutes,
             const double breakEvenAtR, const int beBufferPoints,
             const long magicBase, const double rangeBufferPoints)
   {
      m_signal.Init(enableLondon, enableNewYork, londonHour, londonMinute,
                     newYorkHour, newYorkMinute, rangeMinutes);
      m_exits.Init(timeStopMinutes, breakEvenAtR, beBufferPoints);
      m_magicBase         = magicBase;
      m_rangeBufferPoints = rangeBufferPoints;
      m_takeProfitR       = takeProfitR;
   }

   //-------------------------------------------------------------------
   // Call every tick, BEFORE entry/manage evaluation, to keep the
   // opening-range builder current.
   //-------------------------------------------------------------------
   void UpdateRange(const datetime now, const double bid, const double ask)
   {
      m_signal.UpdateRange(now, bid, ask);
   }

   //-------------------------------------------------------------------
   // Call when NO scalp position is currently open. Returns a request
   // if a breakout signal fires; hasRequest=false otherwise.
   //
   // SL is placed just beyond the OPPOSITE side of the range from the
   // breakout direction (+ buffer), tying the stop to the structure
   // that defined the setup rather than an arbitrary fixed distance.
   //-------------------------------------------------------------------
   ScalpEntryRequest EvaluateEntry(const datetime now, const double bid, const double ask,
                                    const bool higherTFTrendUp, const bool higherTFTrendDown,
                                    const double point)
   {
      ScalpEntryRequest req;
      req.Clear();

      ENUM_SCALP_SESSION firedSession;
      ENUM_SCALP_SIGNAL  sig = m_signal.EvaluateSignal(now, bid, ask, higherTFTrendUp,
                                                        higherTFTrendDown, firedSession);

      if(sig == SCALP_SIGNAL_NONE)
         return req;

      double rangeHigh = m_signal.GetRangeHigh(firedSession);
      double rangeLow  = m_signal.GetRangeLow(firedSession);
      double buffer    = m_rangeBufferPoints * point;

      req.hasRequest = true;
      req.session    = firedSession;
      req.type       = ScalpSignalToType(sig); // +1 or -1

      if(req.type > 0) // long
      {
         req.entryPriceRef   = ask;
         req.stopLossPrice   = rangeLow - buffer;
         double riskDist     = req.entryPriceRef - req.stopLossPrice;
         req.takeProfitPrice = req.entryPriceRef + riskDist * m_takeProfitR;
      }
      else // short
      {
         req.entryPriceRef   = bid;
         req.stopLossPrice   = rangeHigh + buffer;
         double riskDist     = req.stopLossPrice - req.entryPriceRef;
         req.takeProfitPrice = req.entryPriceRef - riskDist * m_takeProfitR;
      }

      req.magicNumber = m_magicBase + (int)firedSession; // +1 London, +2 NY
      req.comment     = StringFormat("InstitutionalEA|SCALP|%s",
                                      firedSession == SCALP_SESSION_LONDON ? "LDN" : "NY");

      return req;
   }

   //-------------------------------------------------------------------
   // Call once execution has actually opened the position (after
   // OrderExecutor confirms a fill), so the breakout signal does not
   // re-arm and fire again for the same session instance.
   //-------------------------------------------------------------------
   void OnEntryFilled(const ENUM_SCALP_SESSION session)
   {
      m_signal.MarkSessionConsumed(session);
   }

   //-------------------------------------------------------------------
   // Call once per open scalp ticket, every tick, to check S2 exit
   // conditions (time-stop / breakeven). Caller builds 'context' from
   // PositionGetX() calls exactly as it already does for trend/range
   // tickets when feeding TradeManager/BreakEven/etc.
   //
   // secondsOpen is passed separately since STradeContext does not
   // carry open time.
   //-------------------------------------------------------------------
   STradeAction EvaluateManage(const STradeContext &context, const int secondsOpen)
   {
      return m_exits.EvaluateScalpExit(context, secondsOpen);
   }
};

#endif // INSTITUTIONALEA_SCALP_MANAGER_MQH
