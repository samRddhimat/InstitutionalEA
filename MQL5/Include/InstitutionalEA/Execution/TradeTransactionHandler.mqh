//+------------------------------------------------------------------+
//|                                       TradeTransactionHandler.mqh |
//|        Processes OnTradeTransaction to log realized exits.        |
//|                                                                   |
//|  v1.8.1: added TradeLog exit logging                             |
//|  v1.8.2: added SessionTradeAllowance P&L feedback on close       |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRADETRANSACTIONHANDLER_MQH
#define INSTITUTIONALEA_TRADETRANSACTIONHANDLER_MQH
#include <InstitutionalEA/Logging/Logger.mqh>
#include <InstitutionalEA/Logging/TradeLog.mqh>
#include <InstitutionalEA/Session/SessionTradeAllowance.mqh>

class CTradeTransactionHandler
{
private:
   long                    m_magic;
   long                    m_scalpMagicBase;
   CLogger                *m_log;
   CTradeLog              *m_tradeLog;
   CSessionTradeAllowance *m_allowance;
   int                     m_signalMode;

public:
   CTradeTransactionHandler()
      : m_magic(0), m_scalpMagicBase(0),
        m_log(NULL), m_tradeLog(NULL), m_allowance(NULL),
        m_signalMode(0) {}

   void Init(const long magic, CLogger *log,
             CTradeLog *tradeLog = NULL,
             CSessionTradeAllowance *allowance = NULL,
             const long scalpMagicBase = 0,
             const int signalMode = 0)
   {
      m_magic          = magic;
      m_log            = log;
      m_tradeLog       = tradeLog;
      m_allowance      = allowance;
      m_scalpMagicBase = scalpMagicBase;
      m_signalMode     = signalMode;
   }

   void SetSignalMode(const int mode) { m_signalMode = mode; }

   void OnTransaction(const MqlTradeTransaction &trans)
   {
      if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
      const ulong deal = trans.deal;
      if(deal == 0) return;
      if(!HistoryDealSelect(deal)) return;

      const long dealMagic = HistoryDealGetInteger(deal, DEAL_MAGIC);
      const bool isMain    = (dealMagic == m_magic);
      const bool isScalp   = (m_scalpMagicBase > 0 &&
                               (dealMagic == m_scalpMagicBase + 1 ||
                                dealMagic == m_scalpMagicBase + 2));

      if(!isMain && !isScalp) return;

      const long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return;

      const string sym    = HistoryDealGetString(deal, DEAL_SYMBOL);
      const double price  = HistoryDealGetDouble(deal, DEAL_PRICE);
      const double vol    = HistoryDealGetDouble(deal, DEAL_VOLUME);
      const double profit = HistoryDealGetDouble(deal, DEAL_PROFIT);
      const ulong  pos    = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);

      // Log to existing Logger
      if(m_log != NULL && isMain)
         m_log.Log("EXIT", sym, "", vol, price, 0.0, 0.0, profit,
                   "deal#" + IntegerToString((long)deal));

      // Log to TradeLog
      if(m_tradeLog != NULL)
      {
         double entryPrice = 0.0;
         if(HistorySelectByPosition(pos))
         {
            const int totalDeals = HistoryDealsTotal();
            for(int i = 0; i < totalDeals; i++)
            {
               const ulong openDeal = HistoryDealGetTicket(i);
               if(HistoryDealGetInteger(openDeal, DEAL_ENTRY) == DEAL_ENTRY_IN &&
                  HistoryDealGetInteger(openDeal, DEAL_POSITION_ID) == (long)pos)
               {
                  entryPrice = HistoryDealGetDouble(openDeal, DEAL_PRICE);
                  break;
               }
            }
         }
         m_tradeLog.LogExit(pos, deal, vol, entryPrice, price, profit, m_signalMode);
      }

      // Feed realized P&L back to session allowance tracker (v1.8.2)
      // so the adaptive allowance can upgrade/downgrade based on results
      if(m_allowance != NULL)
      {
         if(isMain)  m_allowance.OnMainTradeClosed(profit);
         if(isScalp) m_allowance.OnScalpTradeClosed(profit);
      }
   }
};
#endif // INSTITUTIONALEA_TRADETRANSACTIONHANDLER_MQH