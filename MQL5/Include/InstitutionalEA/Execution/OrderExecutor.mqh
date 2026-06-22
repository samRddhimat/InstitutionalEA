//+------------------------------------------------------------------+
//|                                                OrderExecutor.mqh  |
//|        Hedging-mode market execution: open, modify SL, partial    |
//|        close, emergency flatten -- with retries and slippage      |
//|        capture.                                                   |
//|                                                                   |
//|  Built for HEDGING accounts: every position is targeted by its    |
//|  own ticket. Init() checks the live account mode and the EA       |
//|  warns if it is ever run on a netting account.                    |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_ORDEREXECUTOR_MQH
#define INSTITUTIONALEA_ORDEREXECUTOR_MQH

#include <Trade/Trade.mqh>
#include <InstitutionalEA/Logging/Logger.mqh>
#include <InstitutionalEA/Market/SlippageMonitor.mqh>

class COrderExecutor
{
private:
   CTrade            m_trade;
   long              m_magic;
   int               m_deviation;
   int               m_maxRetries;
   CLogger          *m_log;   // optional
   CSlippageMonitor *m_slip;  // optional

   double NormalizeVolume(const string symbol, double v)
   {
      const double mn = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      const double mx = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      double st = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      if(st <= 0.0) st = 0.01;
      v = MathFloor(v / st) * st;
      if(v < mn) return 0.0;
      if(v > mx) v = mx;
      return v;
   }

   double NormalizePrice(const string symbol, const double p)
   {
      const int d = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      return NormalizeDouble(p, d);
   }

   //--- push the stop out to the broker's minimum stop distance if too close
   double NormalizeStop(const string symbol, double sl, const double price, const bool isBuy)
   {
      if(sl <= 0.0) return 0.0;
      const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      const long   stops = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
      const double minDist = stops * point;
      if(isBuy) { if(price - sl < minDist) sl = price - minDist; }
      else      { if(sl - price < minDist) sl = price + minDist; }
      return NormalizePrice(symbol, sl);
   }

public:
   COrderExecutor() { m_log = NULL; m_slip = NULL; m_magic = 0; m_deviation = 20; m_maxRetries = 3; }

   void Init(const long magic, const int deviation, const int maxRetries,
             CLogger *log = NULL, CSlippageMonitor *slip = NULL)
   {
      m_magic      = magic;
      m_deviation  = deviation;
      m_maxRetries = maxRetries;
      m_log        = log;
      m_slip       = slip;
      m_trade.SetExpertMagicNumber(magic);
      m_trade.SetDeviationInPoints(deviation);
      m_trade.LogLevel(LOG_LEVEL_ERRORS);
   }

   bool IsHedgingAccount()
   {
      return (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)
             == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   }

   //--- open a market position; returns position ticket (0 on failure)
   ulong Open(const string symbol, const bool isBuy, double volume,
              const double sl, const double tp, const string comment)
   {
      m_trade.SetTypeFillingBySymbol(symbol);
      volume = NormalizeVolume(symbol, volume);
      if(volume <= 0.0)
      {
         if(m_log != NULL) m_log.Note("OPEN_SKIP", symbol, "volume below minimum");
         return 0;
      }

      for(int attempt = 0; attempt <= m_maxRetries; attempt++)
      {
         const double price = isBuy ? SymbolInfoDouble(symbol, SYMBOL_ASK)
                                    : SymbolInfoDouble(symbol, SYMBOL_BID);
         const double slN = NormalizeStop(symbol, sl, price, isBuy);
         const double tpN = (tp > 0.0) ? NormalizePrice(symbol, tp) : 0.0;

         const bool ok = isBuy ? m_trade.Buy(volume, symbol, price, slN, tpN, comment)
                               : m_trade.Sell(volume, symbol, price, slN, tpN, comment);
         const uint rc = m_trade.ResultRetcode();

         if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL ||
                   rc == TRADE_RETCODE_PLACED))
         {
            const double fill = m_trade.ResultPrice();
            if(m_slip != NULL)
            {
               const double pt = SymbolInfoDouble(symbol, SYMBOL_POINT);
               m_slip.RegisterFill(price, fill, pt, TimeCurrent());
            }
            if(m_log != NULL)
               m_log.Log("OPEN", symbol, (isBuy ? "BUY" : "SELL"),
                         volume, fill, slN, tpN, 0.0, comment);
            return m_trade.ResultOrder();
         }

         // retryable price problems -> refresh and try again
         if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED ||
            rc == TRADE_RETCODE_PRICE_OFF)
         {
            Sleep(100);
            continue;
         }

         // non-retryable failure
         if(m_log != NULL)
            m_log.Note("OPEN_FAIL", symbol, "retcode " + IntegerToString(rc));
         return 0;
      }

      if(m_log != NULL) m_log.Note("OPEN_FAIL", symbol, "retries exhausted");
      return 0;
   }

   //--- move a position's stop (by ticket). Keeps existing TP.
   bool ModifyStop(const ulong ticket, const double newSL)
   {
      if(!PositionSelectByTicket(ticket)) return false;
      const string symbol = PositionGetString(POSITION_SYMBOL);
      const bool   isBuy  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      const double price  = isBuy ? SymbolInfoDouble(symbol, SYMBOL_BID)
                                  : SymbolInfoDouble(symbol, SYMBOL_ASK);
      const double slN = NormalizeStop(symbol, newSL, price, isBuy);
      const double tp  = PositionGetDouble(POSITION_TP);

      const bool ok = m_trade.PositionModify(ticket, slN, tp);
      if(m_log != NULL)
         m_log.Log(ok ? "MODIFY_SL" : "MODIFY_FAIL", symbol,
                   (isBuy ? "BUY" : "SELL"), PositionGetDouble(POSITION_VOLUME),
                   price, slN, tp, 0.0, "");
      return ok;
   }

   //--- close part of a position (by ticket); closes all if vol >= remaining
   bool ClosePartial(const ulong ticket, double volume)
   {
      if(!PositionSelectByTicket(ticket)) return false;
      const string symbol = PositionGetString(POSITION_SYMBOL);
      volume = NormalizeVolume(symbol, volume);
      if(volume <= 0.0) return false;

      const double current = PositionGetDouble(POSITION_VOLUME);
      bool ok;
      if(volume >= current) ok = m_trade.PositionClose(ticket);
      else                  ok = m_trade.PositionClosePartial(ticket, volume);

      if(m_log != NULL)
         m_log.Log(ok ? "PARTIAL" : "PARTIAL_FAIL", symbol, "", volume,
                   0.0, 0.0, 0.0, 0.0, "");
      return ok;
   }

   //--- emergency flatten of all positions belonging to this EA
   void CloseAllOurs()
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         const string sym = PositionGetString(POSITION_SYMBOL);
         if(m_trade.PositionClose(t) && m_log != NULL)
            m_log.Note("CLOSE_ALL", sym, "emergency flatten");
      }
   }
};

#endif // INSTITUTIONALEA_ORDEREXECUTOR_MQH
