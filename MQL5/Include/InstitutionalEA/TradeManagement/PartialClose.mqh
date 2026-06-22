//+------------------------------------------------------------------+
//|                                                 PartialClose.mqh  |
//|        Partial-close logic (pure decision).                      |
//|                                                                   |
//|  Once profit reaches the trigger R-multiple AND no partial has    |
//|  been taken yet, returns the volume to close (a fraction of the   |
//|  INITIAL volume, capped at what remains). Returns 0 otherwise.   |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_PARTIALCLOSE_MQH
#define INSTITUTIONALEA_PARTIALCLOSE_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

class CPartialClose
{
public:
   static double Decide(const STradeContext &c, const double atRThreshold,
                        const double closePct)
   {
      if(c.partialDone)              return 0.0;
      if(ProfitR(c) < atRThreshold)  return 0.0;
      double vol = c.initialVolume * (closePct / 100.0);
      if(vol > c.currentVolume) vol = c.currentVolume;
      return vol;
   }
};

#endif // INSTITUTIONALEA_PARTIALCLOSE_MQH
