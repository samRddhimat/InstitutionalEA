//+------------------------------------------------------------------+
//| ScalpExits.mqh                                                     |
//| InstitutionalEA - Scalp lane exit management (S2)                 |
//| REBUILT v1.7.0 to use the existing STradeContext/STradeAction      |
//| pattern from TradeManagement\TradeTypes.mqh, so scalp exit         |
//| decisions flow through the SAME consumption shape as trend/range   |
//| exits (BreakEven/TrailingStop/etc.) rather than a bespoke one.     |
//|                                                                    |
//| Responsibility: given an open scalp ticket's context, decide       |
//| whether it should be closed (time-stop, not yet profitable) or     |
//| have its SL moved to breakeven. Pure logic, no order execution.    |
//|                                                                    |
//| Design (locked spec, v1.7.0):                                      |
//|  - Fixed TP is set as a real broker TP price AT ENTRY (handled by  |
//|    ScalpManager when building the entry request) - the broker      |
//|    fills it directly, so it never appears as a decision in here.   |
//|  - Time-stop: if InpScalpTimeStopMinutes has elapsed since open     |
//|    AND ProfitR(context) <= 0 (not yet profitable), force-close at   |
//|    market via STradeAction.closePortion=true, closeVolume=full.     |
//|    If already profitable when the timer elapses, do nothing - let   |
//|    it ride toward the fixed TP or further price action.            |
//|  - BreakEven: once ProfitR(context) >= InpScalpBreakEvenAtR, move    |
//|    SL to entry + buffer, using TighterSL()/IsImprovement() from      |
//|    TradeTypes.mqh so the move can only ever protect, never loosen   |
//|    (same guarantee the trend/range lane's ratchet already gives).   |
//|  - No trailing, no partial-close, no profit-lock in this lane.      |
//|                                                                    |
//| STradeContext field usage note: 'beDone' is reused exactly as the   |
//| trend/range lane uses it (has breakeven already been applied to     |
//| this ticket?) so callers tracking scalp tickets can use the SAME    |
//| per-ticket bookkeeping pattern as trend/range tickets, rather than   |
//| inventing a parallel "alreadyAtBE" tracking mechanism.               |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SCALP_EXITS_MQH
#define INSTITUTIONALEA_SCALP_EXITS_MQH

#include "ScalpTypes.mqh"
#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

//+------------------------------------------------------------------+
//| CScalpExits                                                       |
//| Stateless evaluator - one call per open scalp ticket per tick.    |
//+------------------------------------------------------------------+
class CScalpExits
{
private:
   int      m_timeStopMinutes;    // InpScalpTimeStopMinutes
   double   m_breakEvenAtR;       // InpScalpBreakEvenAtR (must be < TP's R, enforced by caller/Inputs validation)
   int      m_beBufferPoints;     // InpScalpBreakEvenBufferPts

public:
   void Init(const int timeStopMinutes, const double breakEvenAtR, const int beBufferPoints)
   {
      m_timeStopMinutes = timeStopMinutes;
      m_breakEvenAtR    = breakEvenAtR;
      m_beBufferPoints  = beBufferPoints;
   }

   //---------------------------------------------------------------
   // EvaluateScalpExit
   //   context     : STradeContext for the open scalp ticket (caller
   //                 populates this from PositionGetX() calls, same
   //                 pattern as the trend/range lane already does for
   //                 BreakEven/TrailingStop/etc.)
   //   secondsOpen : elapsed seconds since the ticket opened (not part
   //                 of STradeContext - passed separately since
   //                 TradeTypes.mqh's struct doesn't carry open time)
   //
   // Returns an STradeAction. action.modifySL / action.closePortion
   // follow the SAME contract trend/range exits already use, so the
   // caller's existing "apply an STradeAction" code (in OrderExecutor /
   // wherever TradeManager's decisions get applied) can be reused
   // as-is for scalp tickets too.
   //---------------------------------------------------------------
   STradeAction EvaluateScalpExit(const STradeContext &context, const int secondsOpen)
   {
      STradeAction action;
      action.modifySL     = false;
      action.newSL        = context.currentSL;
      action.closePortion = false;
      action.closeVolume  = 0.0;
      action.reason       = "";

      if(context.initialRisk <= 0.0)
      {
         action.reason = "invalid risk distance";
         return action;
      }

      double currentR     = ProfitR(context);
      bool   isProfitable = currentR > 0.0;
      double elapsedMinutes = secondsOpen / 60.0;

      // --- Time-stop check (only force-close if NOT profitable) -----
      if(elapsedMinutes >= m_timeStopMinutes && !isProfitable)
      {
         action.closePortion = true;
         action.closeVolume  = context.currentVolume; // full close - scalp lane has no partials
         action.reason = StringFormat("scalp time-stop: %.1fmin elapsed, not profitable (R=%.2f)",
                                       elapsedMinutes, currentR);
         return action;
      }

      // --- BreakEven check (only if not already done, and only if it ---
      // --- would actually move the SL forward, never backward) ---------
      if(!context.beDone && currentR >= m_breakEvenAtR)
      {
         double bufferPrice = m_beBufferPoints * context.point;
         double candidateSL = (context.type > 0) ? (context.entry + bufferPrice)
                                                   : (context.entry - bufferPrice);

         if(IsImprovement(context.type, candidateSL, context.currentSL))
         {
            action.modifySL = true;
            action.newSL    = TighterSL(context.type, candidateSL, context.currentSL);
            action.reason   = StringFormat("scalp breakeven: R=%.2f >= trigger %.2f",
                                            currentR, m_breakEvenAtR);
            return action;
         }
      }

      action.reason = StringFormat("scalp hold: R=%.2f, elapsed=%.1fmin", currentR, elapsedMinutes);
      return action;
   }

   double GetBreakEvenAtR()     const { return m_breakEvenAtR; }
   int    GetTimeStopMinutes()  const { return m_timeStopMinutes; }
};

#endif // INSTITUTIONALEA_SCALP_EXITS_MQH
