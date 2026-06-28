//+------------------------------------------------------------------+
//|                                                PositionSizing.mqh |
//|        Layered position-sizing pipeline (multiple constraints)    |
//|                                                                   |
//|  ONE responsibility: turn a trade intention into a SAFE lot size. |
//|                                                                   |
//|  Final lot = MIN(                                                 |
//|     RiskBasedLot,        // risk % of equity over the stop        |
//|     MaxLotPerTrade,      // hard absolute cap                     |
//|     MarginLimitedLot,    // free-margin usage cap                 |
//|     SymbolExposureLot,   // remaining per-symbol risk budget      |
//|     PortfolioExposureLot // remaining portfolio risk budget       |
//|  )                                                                |
//|  ...and 0 if a volatility floor or minimum-volume rule vetoes it. |
//|                                                                   |
//|  Pipeline order (matches the agreed spec):                        |
//|   1. ATR  2. stop distance  3. apply MIN stop  4. risk-based lot  |
//|   5. max-lot cap  6. margin cap  7. symbol exposure               |
//|   8. portfolio exposure  9. volatility floor  10. normalise       |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_POSITIONSIZING_MQH
#define INSTITUTIONALEA_POSITIONSIZING_MQH

#include <InstitutionalEA/Config/Inputs.mqh>
#include <InstitutionalEA/Risk/ExposureTracker.mqh>

class CPositionSizing
{
private:
   CExposureTracker m_exposure;

   //--- ATR handle cache (one handle per symbol)
   string m_symbols[];
   int    m_handles[];

   int GetATRHandle(const string symbol)
   {
      for(int i = 0; i < ArraySize(m_symbols); i++)
         if(m_symbols[i] == symbol)
            return m_handles[i];

      const int h = iATR(symbol, InpATRTimeframe, InpATRPeriod);
      if(h == INVALID_HANDLE)
         return INVALID_HANDLE;

      const int sz = ArraySize(m_symbols);
      ArrayResize(m_symbols, sz + 1);
      ArrayResize(m_handles, sz + 1);
      m_symbols[sz] = symbol;
      m_handles[sz] = h;
      return h;
   }

   //--- latest ATR value (price units)
   double GetATR(const string symbol)
   {
      const int h = GetATRHandle(symbol);
      if(h == INVALID_HANDLE) return 0.0;
      double buf[];
      if(CopyBuffer(h, 0, 0, 1, buf) < 1) return 0.0;
      return buf[0];
   }

   //--- rolling-average ATR baseline (price units)
   double GetATRBaseline(const string symbol)
   {
      const int h = GetATRHandle(symbol);
      if(h == INVALID_HANDLE) return 0.0;
      const int n = InpATR_MA_Period;
      double buf[];
      if(CopyBuffer(h, 0, 0, n, buf) < n) return 0.0;
      double s = 0.0;
      for(int i = 0; i < n; i++) s += buf[i];
      return s / n;
   }

   //--- money lost on 1.0 lot if price travels stopPriceDistance to the stop
   double LossPerLot(const string symbol, const ENUM_ORDER_TYPE type,
                     const double stopPriceDistance)
   {
      const double entry = (type == ORDER_TYPE_BUY)
                           ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(symbol, SYMBOL_BID);
      const double sl = (type == ORDER_TYPE_BUY)
                        ? entry - stopPriceDistance
                        : entry + stopPriceDistance;
      double profit = 0.0;
      if(!OrderCalcProfit(type, symbol, 1.0, entry, sl, profit))
         return 0.0;
      return MathAbs(profit);
   }

   //--- largest lot whose required margin stays within the budget.
   //    freeMargin is injected (live value from the EA, synthetic in tests) so
   //    this stays pure and testable, exactly like RiskState's equity input.
   double MarginLimitedLot(const string symbol, const ENUM_ORDER_TYPE type,
                           const double freeMargin)
   {
      const double price = (type == ORDER_TYPE_BUY)
                           ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(symbol, SYMBOL_BID);
      double marginPerLot = 0.0;
      if(!OrderCalcMargin(type, symbol, 1.0, price, marginPerLot))
         return -1.0; // unknown -> do not constrain
      if(marginPerLot <= 0.0)
         return -1.0;
      const double budget = freeMargin * (InpMaxMarginUsagePct / 100.0);
      return budget / marginPerLot;
   }

   //--- lot that consumes the remaining per-symbol risk budget
   double SymbolExposureLot(const string symbol, const double equity,
                            const double lossPerLot)
   {
      const double curPct = m_exposure.CombinedSymbolRiskPercent(
                          symbol, InpMagicNumber, InpScalpMagicBase, equity);
      const double remainPct = InpMaxSymbolRiskPct - curPct;
      if(remainPct <= 0.0) return 0.0; // no room at all
      if(lossPerLot  <= 0.0) return -1.0;
      const double remainMoney = equity * remainPct / 100.0;
      return remainMoney / lossPerLot;
   }

   //--- lot that consumes the remaining portfolio risk budget
   double PortfolioExposureLot(const double equity, const double lossPerLot)
   {
      const double curPct = m_exposure.CombinedPortfolioRiskPercent(InpMagicNumber, InpScalpMagicBase, equity);
      const double remainPct = InpMaxPortfolioRiskPct - curPct;
      if(remainPct <= 0.0) return 0.0;
      if(lossPerLot  <= 0.0) return -1.0;
      const double remainMoney = equity * remainPct / 100.0;
      return remainMoney / lossPerLot;
   }

   //--- lot whose NOTIONAL (lot x contract x price) stays within
   //    InpMaxNotionalPctEquity of equity. Scales correctly across
   //    instruments (gold / FX / crypto) where an absolute lot cap does
   //    not. Returns -1.0 when disabled or inputs are unavailable.
   double NotionalCapLot(const string symbol, const ENUM_ORDER_TYPE type,
                         const double equity)
   {
      if(InpMaxNotionalPctEquity <= 0.0) return -1.0;   // disabled
      const double price = (type == ORDER_TYPE_BUY)
                           ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(symbol, SYMBOL_BID);
      const double contract = SymbolInfoDouble(symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      if(price <= 0.0 || contract <= 0.0) return -1.0;
      const double maxNotional = equity * (InpMaxNotionalPctEquity / 100.0);
      return maxNotional / (contract * price);
   }

   //--- decimal places implied by the volume step
   int LotDigits(const double step) const
   {
      if(step <= 0.0) return 2;
      int d = 0; double s = step;
      while(s < 1.0 && d < 8) { s *= 10.0; d++; }
      return d;
   }

   //--- snap to broker volume step / min / max. Returns 0 if below min.
   double NormalizeLot(const string symbol, double lot)
   {
      const double minv = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      const double maxv = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      double step       = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      if(step <= 0.0) step = 0.01;

      lot = MathFloor(lot / step) * step;
      lot = NormalizeDouble(lot, LotDigits(step));

      if(lot < minv) return 0.0;   // cannot place a valid order
      if(lot > maxv) lot = maxv;
      return lot;
   }

public:
   //--- compute the final, safe lot size.
   //    equity        : pass AccountInfoDouble(ACCOUNT_EQUITY) live, or synthetic in tests
   //    freeMargin    : pass AccountInfoDouble(ACCOUNT_MARGIN_FREE) live, or synthetic in tests
   //    riskMultiplier: from RiskState (1.0 normal, <1.0 in warning tier)
   //    outStopPoints : chosen stop distance in points (so the caller sets the same SL)
   //    outReason     : which constraint set the final size (for logging)
   //    returns 0.0 when no trade should be placed.
   double CalculateLot(const string symbol, const ENUM_ORDER_TYPE type,
                       const double equity, const double freeMargin,
                       const double riskMultiplier,
                       double &outStopPoints, string &outReason)
   {
      outStopPoints = 0.0;
      outReason     = "";

      const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      if(point <= 0.0) { outReason = "bad point value"; return 0.0; }

      const double atr     = GetATR(symbol);
      const double atrBase = GetATRBaseline(symbol);
      if(atr <= 0.0) { outReason = "ATR unavailable"; return 0.0; }

      // (9) volatility floor — checked early so we never size a dead market
      if(atrBase > 0.0 && atr < atrBase * InpVolatilityFloorRatio)
      {
         outReason = "volatility floor (ATR compressed)";
         return 0.0;
      }

      // (2,3) stop distance with minimum applied
      const double atrStopPrice = atr * InpStopATRMultiplier;
      const double minStopPrice = InpMinimumStopPoints * point;
      const double stopPrice    = MathMax(atrStopPrice, minStopPrice);
      outStopPoints = stopPrice / point;

      const double lossPerLot = LossPerLot(symbol, type, stopPrice);
      if(lossPerLot <= 0.0) { outReason = "loss-per-lot calc failed"; return 0.0; }

      // (4) risk-based lot
      const double riskMoney = equity * (InpRiskPercent / 100.0) * riskMultiplier;
      double lot    = riskMoney / lossPerLot;
      string reason = "risk-based";

      // (5) hard max lot cap
      if(InpMaxLotPerTrade > 0.0 && lot > InpMaxLotPerTrade)
      { lot = InpMaxLotPerTrade; reason = "max-lot cap"; }

      // (5b) notional cap — scales across instruments (gold/FX/crypto)
      const double notLot = NotionalCapLot(symbol, type, equity);
      if(notLot >= 0.0 && lot > notLot)
      { lot = notLot; reason = "notional cap"; }

      // (6) margin cap
      const double marginLot = MarginLimitedLot(symbol, type, freeMargin);
      if(marginLot >= 0.0 && lot > marginLot)
      { lot = marginLot; reason = "margin cap"; }

      // (7) symbol exposure cap
      const double symLot = SymbolExposureLot(symbol, equity, lossPerLot);
      if(symLot >= 0.0 && lot > symLot)
      { lot = symLot; reason = "symbol exposure cap"; }

      // (8) portfolio exposure cap
      const double portLot = PortfolioExposureLot(equity, lossPerLot);
      if(portLot >= 0.0 && lot > portLot)
      { lot = portLot; reason = "portfolio exposure cap"; }

      // (10) normalise to broker volume rules
      const double finalLot = NormalizeLot(symbol, lot);
      if(finalLot <= 0.0)
      { outReason = "below min volume after caps (" + reason + ")"; return 0.0; }

      outReason = reason;
      return finalLot;
   }

   //--- release ATR handles
   void Deinit()
   {
      for(int i = 0; i < ArraySize(m_handles); i++)
         if(m_handles[i] != INVALID_HANDLE)
            IndicatorRelease(m_handles[i]);
      ArrayResize(m_symbols, 0);
      ArrayResize(m_handles, 0);
   }
};

#endif // INSTITUTIONALEA_POSITIONSIZING_MQH
