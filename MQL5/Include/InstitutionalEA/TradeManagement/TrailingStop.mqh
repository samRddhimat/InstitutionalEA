//+------------------------------------------------------------------+
//|                                                 TrailingStop.mqh  |
//|        ATR trailing-stop logic (pure decision).                  |
//|                                                                   |
//|  Once profit reaches the start R-multiple, proposes a stop ATR*   |
//|  mult away from current price. Returns the CANDIDATE stop; the     |
//|  manager applies the ratchet so it can only ever tighten.        |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRAILINGSTOP_MQH
#define INSTITUTIONALEA_TRAILINGSTOP_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

class CTrailingStop
{
public:
   static double DesiredSL(const STradeContext &c, const double startR,
                           const double atrMult)
   {
      if(ProfitR(c) < startR) return c.currentSL; // not trailing yet
      if(c.atr <= 0.0)        return c.currentSL; // no ATR -> no trail
      const double dist = c.atr * atrMult;
      return (c.type > 0) ? (c.currentPrice - dist)
                          : (c.currentPrice + dist);
   }
};

#endif // INSTITUTIONALEA_TRAILINGSTOP_MQH
