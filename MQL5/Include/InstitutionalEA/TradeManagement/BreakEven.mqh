//+------------------------------------------------------------------+
//|                                                    BreakEven.mqh  |
//|        Break-even stop logic (pure decision).                    |
//|                                                                   |
//|  Once profit reaches the trigger R-multiple, proposes moving the  |
//|  stop to entry +/- a small buffer (to cover spread/commission).   |
//|  Returns the CANDIDATE stop; the manager decides whether it is an |
//|  improvement and applies the ratchet.                             |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_BREAKEVEN_MQH
#define INSTITUTIONALEA_BREAKEVEN_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

class CBreakEven
{
public:
   static double DesiredSL(const STradeContext &c, const double atRThreshold,
                           const double bufferPrice)
   {
      if(ProfitR(c) < atRThreshold) return c.currentSL; // not yet
      return (c.type > 0) ? (c.entry + bufferPrice)
                          : (c.entry - bufferPrice);
   }
};

#endif // INSTITUTIONALEA_BREAKEVEN_MQH
