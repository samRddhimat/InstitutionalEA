//+------------------------------------------------------------------+
//|                                                   ProfitLock.mqh  |
//|        Second-stage profit-lock stop logic (pure decision).      |
//|                                                                   |
//|  Once profit reaches 'triggerR' (which may be BELOW 1R), proposes |
//|  a stop that locks in 'keepFraction' of the CURRENT profit.       |
//|  Example: SELL entry 4087.74, price 4080.00, keep 0.75 ->         |
//|     locked = 0.75 * (4087.74 - 4080.00) = 5.805                   |
//|     stop    = 4087.74 - 5.805 = 4081.935   (a locked-in profit)   |
//|                                                                   |
//|  It returns only the CANDIDATE stop. The manager applies the      |
//|  never-loosen ratchet, so feeding it the candidate each tick      |
//|  effectively protects 'keepFraction' of the PEAK profit reached.  |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_PROFITLOCK_MQH
#define INSTITUTIONALEA_PROFITLOCK_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

class CProfitLock
{
public:
   //--- keepFraction is 0..1 (e.g. 0.75 to protect 75% of profit)
   static double DesiredSL(const STradeContext &c, const double triggerR,
                           const double keepFraction)
   {
      if(ProfitR(c) < triggerR) return c.currentSL;      // not armed yet

      const double profitPrice = (c.type > 0) ? (c.currentPrice - c.entry)
                                              : (c.entry - c.currentPrice);
      if(profitPrice <= 0.0) return c.currentSL;          // not actually in profit

      const double locked = keepFraction * profitPrice;
      return (c.type > 0) ? (c.entry + locked)
                          : (c.entry - locked);
   }
};

#endif // INSTITUTIONALEA_PROFITLOCK_MQH
