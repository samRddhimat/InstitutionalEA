//+------------------------------------------------------------------+
//|                                              ExposureTracker.mqh  |
//|       Live per-symbol and portfolio open-risk measurement         |
//|                                                                   |
//|  ONE responsibility: read currently open positions belonging to   |
//|  this EA (by magic number) and report how much risk is already    |
//|  committed — in money and as a % of equity.                       |
//|                                                                   |
//|  "Risk" of an open position = money lost if price reaches its     |
//|  stop loss, computed broker-accurately via OrderCalcProfit.       |
//|  Positions without a stop loss contribute 0 here (their risk is   |
//|  unbounded and is handled elsewhere — the EA always sets a stop). |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_EXPOSURETRACKER_MQH
#define INSTITUTIONALEA_EXPOSURETRACKER_MQH

class CExposureTracker
{
private:
   //--- risk money of the currently *selected* position
   double SelectedPositionRiskMoney() const
   {
      const string sym  = PositionGetString(POSITION_SYMBOL);
      const double vol   = PositionGetDouble(POSITION_VOLUME);
      const double open  = PositionGetDouble(POSITION_PRICE_OPEN);
      const double sl    = PositionGetDouble(POSITION_SL);
      const long   ptype = PositionGetInteger(POSITION_TYPE);

      if(sl <= 0.0 || vol <= 0.0)
         return 0.0; // no stop / no volume -> not counted here

      const ENUM_ORDER_TYPE ot = (ptype == POSITION_TYPE_BUY)
                                 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

      double profit = 0.0;
      if(!OrderCalcProfit(ot, sym, vol, open, sl, profit))
         return 0.0;

      return MathAbs(profit); // loss-at-stop magnitude
   }

public:
   //--- total risk money for one symbol
   double SymbolRiskMoney(const string symbol, const long magic) const
   {
      double total = 0.0;
      const int n = PositionsTotal();
      for(int i = n - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i); // selects the position
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
         total += SelectedPositionRiskMoney();
      }
      return total;
   }

   //--- total risk money across all symbols
   double PortfolioRiskMoney(const long magic) const
   {
      double total = 0.0;
      const int n = PositionsTotal();
      for(int i = n - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         total += SelectedPositionRiskMoney();
      }
      return total;
   }

   //--- as a percentage of equity
   double SymbolRiskPercent(const string symbol, const long magic, const double equity) const
   {
      if(equity <= 0.0) return 0.0;
      return SymbolRiskMoney(symbol, magic) / equity * 100.0;
   }

   double PortfolioRiskPercent(const long magic, const double equity) const
   {
      if(equity <= 0.0) return 0.0;
      return PortfolioRiskMoney(magic) / equity * 100.0;
   }

   //--- count of open positions for a symbol
   int CountSymbolPositions(const string symbol, const long magic) const
   {
      int count = 0;
      const int n = PositionsTotal();
      for(int i = n - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
         count++;
      }
      return count;
   }
};

#endif // INSTITUTIONALEA_EXPOSURETRACKER_MQH
