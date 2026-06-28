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
   
       //-------------------------------------------------------------------
   // GetCombinedSymbolExposure
   //   Sums notional/risk exposure for 'symbol' across ALL positions
   //   belonging to this EA - both the main magic number AND any scalp
   //   magic numbers (InpScalpMagicBase + 1, +2, i.e. London/NY offsets)
   //   - rather than filtering to a single magic number. This is what
   //   lets the two lanes share one real risk ceiling instead of each
   //   silently assuming the other doesn't exist.
   //-------------------------------------------------------------------
   double GetCombinedSymbolExposure(const string symbol,
                                     const int mainMagic,
                                     const int scalpMagicBase)
   {
      double totalExposure = 0.0;
      int total = PositionsTotal();

      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(!PositionSelectByTicket(ticket)) continue;

         string posSymbol = PositionGetString(POSITION_SYMBOL);
         if(posSymbol != symbol) continue;

         long posMagic = PositionGetInteger(POSITION_MAGIC);
         bool isOurs = (posMagic == mainMagic) ||
                       (posMagic >= scalpMagicBase && posMagic <= scalpMagicBase + 10);
         if(!isOurs) continue;

         double volume = PositionGetDouble(POSITION_VOLUME);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         // NOTE: use whatever notional/risk calculation your existing
         // per-magic exposure method already uses here (contract size,
         // tick value, etc.) - this is a SUM across tickets, the actual
         // per-ticket math should mirror your existing single-magic
         // version exactly. Do not reinvent the per-ticket formula.
         totalExposure += volume * openPrice; // placeholder - replace with
                                               // your real notional calc
      }

      return totalExposure;
   }

   /******/
   //--- portfolio-wide risk money across MULTIPLE magic numbers (all symbols)
   double PortfolioRiskMoneyMulti(const long &magics[]) const
   {
      double total = 0.0;
      const int n = PositionsTotal();
      for(int i = n - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
   
         const long posMagic = PositionGetInteger(POSITION_MAGIC);
         bool matches = false;
         for(int m = 0; m < ArraySize(magics); m++)
         {
            if(posMagic == magics[m]) { matches = true; break; }
         }
         if(!matches) continue;
   
         total += SelectedPositionRiskMoney();
      }
      return total;
   }
   
   //--- convenience overload + percent version, matching the symbol-level pattern
   double CombinedPortfolioRiskMoney(const long mainMagic, const long scalpMagicBase) const
   {
      long magics[3];
      magics[0] = mainMagic;
      magics[1] = scalpMagicBase + 1;
      magics[2] = scalpMagicBase + 2;
      return PortfolioRiskMoneyMulti(magics);
   }
   
   double CombinedPortfolioRiskPercent(const long mainMagic, const long scalpMagicBase,
                                        const double equity) const
   {
      if(equity <= 0.0) return 0.0;
      return CombinedPortfolioRiskMoney(mainMagic, scalpMagicBase) / equity * 100.0;
   }   
      
   /******/


      //--- total risk money for one symbol, across MULTIPLE magic numbers.
   double SymbolRiskMoneyMulti(const string symbol, const long &magics[]) const
   {
      double total = 0.0;
      const int n = PositionsTotal();
      for(int i = n - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
   
         const long posMagic = PositionGetInteger(POSITION_MAGIC);
         bool matches = false;
         for(int m = 0; m < ArraySize(magics); m++)
         {
            if(posMagic == magics[m]) { matches = true; break; }
         }
         if(!matches) continue;
   
         total += SelectedPositionRiskMoney();
      }
      return total;
   }
   
   //--- convenience overload: main magic + scalp magic base (expands to base+1, base+2)
   double CombinedSymbolRiskMoney(const string symbol, const long mainMagic,
                                   const long scalpMagicBase) const
   {
      long magics[3];
      magics[0] = mainMagic;
      magics[1] = scalpMagicBase + 1; // SCALP_SESSION_LONDON
      magics[2] = scalpMagicBase + 2; // SCALP_SESSION_NEWYORK
      return SymbolRiskMoneyMulti(symbol, magics);
   }
   
   //--- as a percentage of equity, combined across lanes
   double CombinedSymbolRiskPercent(const string symbol, const long mainMagic,
                                     const long scalpMagicBase, const double equity) const
   {
      if(equity <= 0.0) return 0.0;
      return CombinedSymbolRiskMoney(symbol, mainMagic, scalpMagicBase) / equity * 100.0;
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
