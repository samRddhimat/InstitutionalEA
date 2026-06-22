//+------------------------------------------------------------------+
//|                                                   TradeTypes.mqh  |
//|        Shared types + helpers for the trade-management modules.   |
//|                                                                   |
//|  STradeContext describes a live position's state (all the inputs  |
//|  the management logic needs). STradeAction is what the manager    |
//|  decides to DO. Keeping these pure (no order calls) is what makes  |
//|  the logic unit-testable with synthetic positions.               |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRADETYPES_MQH
#define INSTITUTIONALEA_TRADETYPES_MQH

struct STradeContext
{
   ulong  ticket;
   string symbol;         // for structure-based trailing (reads swing highs/lows)
   int    type;           // +1 = long, -1 = short
   double entry;          // entry price
   double initialRisk;    // price distance of the ORIGINAL stop (> 0) = 1R
   double currentPrice;   // current market price
   double currentSL;      // current stop-loss price
   double initialVolume;  // volume the position was opened with
   double currentVolume;  // volume remaining now
   double atr;            // ATR in price units (for trailing)
   double point;          // symbol point (to convert point buffers to price)
   bool   partialDone;    // has the partial close already happened?
   bool   beDone;         // has break-even already been applied?
};

struct STradeAction
{
   bool   modifySL;       // should the stop be moved?
   double newSL;          // ...to this price
   bool   closePortion;   // should part of the position be closed?
   double closeVolume;    // ...this much volume
   string reason;         // human-readable explanation (for logging)
};

//--- profit in R multiples (negative if the trade is losing)
double ProfitR(const STradeContext &c)
{
   if(c.initialRisk <= 0.0) return 0.0;
   const double prof = (c.type > 0) ? (c.currentPrice - c.entry)
                                     : (c.entry - c.currentPrice);
   return prof / c.initialRisk;
}

//--- the tighter (more protective) of two stops
double TighterSL(const int type, const double a, const double b)
{
   return (type > 0) ? MathMax(a, b) : MathMin(a, b);
}

//--- is 'candidate' a protective improvement over the current stop?
bool IsImprovement(const int type, const double candidate, const double currentSL)
{
   return (type > 0) ? (candidate > currentSL) : (candidate < currentSL);
}

//--- is 'sl' a structurally valid stop given the current price?
bool IsValidStop(const int type, const double sl, const double price)
{
   return (type > 0) ? (sl < price) : (sl > price);
}

#endif // INSTITUTIONALEA_TRADETYPES_MQH
