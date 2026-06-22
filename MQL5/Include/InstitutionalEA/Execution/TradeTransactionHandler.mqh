//+------------------------------------------------------------------+
//|                                       TradeTransactionHandler.mqh |
//|        Processes OnTradeTransaction to log realized exits.        |
//|                                                                   |
//|  Entries are logged synchronously by OrderExecutor. This handler  |
//|  catches the OTHER side -- positions that close (including stop    |
//|  or take-profit hits the EA did not directly initiate) -- and     |
//|  records realized P&L, so the log/CSV is complete.               |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRADETRANSACTIONHANDLER_MQH
#define INSTITUTIONALEA_TRADETRANSACTIONHANDLER_MQH

#include <InstitutionalEA/Logging/Logger.mqh>

class CTradeTransactionHandler
{
private:
   long     m_magic;
   CLogger *m_log;

public:
   CTradeTransactionHandler() { m_magic = 0; m_log = NULL; }

   void Init(const long magic, CLogger *log) { m_magic = magic; m_log = log; }

   void OnTransaction(const MqlTradeTransaction &trans)
   {
      if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;

      const ulong deal = trans.deal;
      if(deal == 0) return;
      if(!HistoryDealSelect(deal)) return;
      if(HistoryDealGetInteger(deal, DEAL_MAGIC) != m_magic) return;

      const long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return;

      const string sym    = HistoryDealGetString(deal, DEAL_SYMBOL);
      const double price  = HistoryDealGetDouble(deal, DEAL_PRICE);
      const double vol    = HistoryDealGetDouble(deal, DEAL_VOLUME);
      const double profit = HistoryDealGetDouble(deal, DEAL_PROFIT);

      if(m_log != NULL)
         m_log.Log("EXIT", sym, "", vol, price, 0.0, 0.0, profit,
                   "deal#" + IntegerToString((long)deal));
   }
};

#endif // INSTITUTIONALEA_TRADETRANSACTIONHANDLER_MQH
