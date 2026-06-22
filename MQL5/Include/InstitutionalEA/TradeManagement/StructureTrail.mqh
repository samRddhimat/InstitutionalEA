//+------------------------------------------------------------------+
//|                                                StructureTrail.mqh |
//|        Support/Resistance (swing-structure) trailing logic.      |
//|                                                                   |
//|  For a long: finds the most recent confirmed SWING LOW below      |
//|  price (a bar whose low is lower than `strength` bars on each     |
//|  side -- a pivot / support) and proposes a stop just beneath it.  |
//|  For a short: mirror with swing highs (resistance).               |
//|                                                                   |
//|  Returns a CANDIDATE stop; the manager applies the never-loosen   |
//|  ratchet, so structure only ever TIGHTENS the stop. As price      |
//|  climbs and prints higher swing lows, the stop ratchets up under  |
//|  each new support; a break of support lets the stop get hit.      |
//|                                                                   |
//|  Heuristic by nature: the swing definition (strength/lookback)    |
//|  changes the levels, it lags by `strength` bars, and it can       |
//|  whipsaw in choppy markets. Tune + backtest.                     |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_STRUCTURETRAIL_MQH
#define INSTITUTIONALEA_STRUCTURETRAIL_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>
#include <InstitutionalEA/Config/Inputs.mqh>

class CStructureTrail
{
private:
   //--- most recent confirmed swing low (shift) whose low is below refPrice
   static double FindSwingLow(const string symbol, const ENUM_TIMEFRAMES tf,
                              const int strength, const int lookback, const double refPrice)
   {
      for(int i = strength + 1; i <= lookback; i++)
      {
         const double lowI = iLow(symbol, tf, i);
         if(lowI <= 0.0) continue;
         bool isSwing = true;
         for(int k = 1; k <= strength; k++)
         {
            const double recent = iLow(symbol, tf, i - k); // newer side
            const double older  = iLow(symbol, tf, i + k); // older side
            if(recent <= 0.0 || older <= 0.0 || recent <= lowI || older <= lowI)
            { isSwing = false; break; }
         }
         if(isSwing && lowI < refPrice) return lowI;
      }
      return 0.0;
   }

   //--- most recent confirmed swing high (shift) whose high is above refPrice
   static double FindSwingHigh(const string symbol, const ENUM_TIMEFRAMES tf,
                               const int strength, const int lookback, const double refPrice)
   {
      for(int i = strength + 1; i <= lookback; i++)
      {
         const double hiI = iHigh(symbol, tf, i);
         if(hiI <= 0.0) continue;
         bool isSwing = true;
         for(int k = 1; k <= strength; k++)
         {
            const double recent = iHigh(symbol, tf, i - k);
            const double older  = iHigh(symbol, tf, i + k);
            if(recent <= 0.0 || older <= 0.0 || recent >= hiI || older >= hiI)
            { isSwing = false; break; }
         }
         if(isSwing && hiI > refPrice) return hiI;
      }
      return 0.0;
   }

public:
   static double DesiredSL(const STradeContext &c, const int strength,
                           const int lookback, const double bufferPrice)
   {
      if(c.symbol == "") return c.currentSL; // no symbol -> can't read structure
      if(c.type > 0)
      {
         const double lvl = FindSwingLow(c.symbol, InpEntryTF, strength, lookback, c.currentPrice);
         if(lvl <= 0.0) return c.currentSL;
         return lvl - bufferPrice;
      }
      else
      {
         const double lvl = FindSwingHigh(c.symbol, InpEntryTF, strength, lookback, c.currentPrice);
         if(lvl <= 0.0) return c.currentSL;
         return lvl + bufferPrice;
      }
   }
};

#endif // INSTITUTIONALEA_STRUCTURETRAIL_MQH
