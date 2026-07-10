//+------------------------------------------------------------------+
//| SessionTradeAllowance.mqh                                         |
//| InstitutionalEA v1.8.2 - per-session adaptive trade limiter      |
//|                                                                   |
//| Tracks trade count and closed P&L per session (London/NY/Asian)  |
//| and returns the current allowance based on session profitability: |
//|                                                                   |
//| Main lane:                                                         |
//|   Losing  (closed P&L < $0)   : InpMainLaneLosing  (default 3)  |
//|   Base    (P&L between 0-$50) : InpMainLaneBase    (default 7)  |
//|   Profit  (closed P&L > $50)  : InpMainLaneProfitable (default 10)|
//|                                                                   |
//| Scalp lane (tracked independently):                               |
//|   Losing  (closed P&L < $0)   : InpScalpLaneLosing  (default 2) |
//|   Base    (P&L between 0-$50) : InpScalpLaneBase    (default 5) |
//|   Profit  (closed P&L > $50)  : InpScalpLaneProfitable (default 7)|
//|                                                                   |
//| Session boundaries (UTC+3 broker):                                |
//|   Asian   : 00:00 - 07:00                                        |
//|   London  : 07:00 - 13:00                                        |
//|   LDN_NY  : 13:00 - 16:00                                        |
//|   NewYork : 16:00 - 22:00                                        |
//|                                                                   |
//| P&L tracking: closed trades only (realized), not floating.        |
//| Resets automatically when session boundary is crossed.            |
//| All allowance values are exposed as inputs for .set file tuning.  |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SESSION_TRADE_ALLOWANCE_MQH
#define INSTITUTIONALEA_SESSION_TRADE_ALLOWANCE_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

//--- session identifier
enum ENUM_TRADE_SESSION
{
   TS_ASIAN   = 0,
   TS_LONDON  = 1,
   TS_LDN_NY  = 2,
   TS_NEWYORK = 3
};

//+------------------------------------------------------------------+
//| Single-lane session state                                         |
//+------------------------------------------------------------------+
struct SLaneSessionState
{
   int    tradesThisSession;   // entries placed so far this session
   double closedPnLThisSession; // sum of realized P&L this session

   void Reset()
   {
      tradesThisSession    = 0;
      closedPnLThisSession = 0.0;
   }
};

//+------------------------------------------------------------------+
//| CSessionTradeAllowance                                            |
//+------------------------------------------------------------------+
class CSessionTradeAllowance
{
private:
   // Current session tracking
   ENUM_TRADE_SESSION m_currentSession;
   SLaneSessionState  m_main;
   SLaneSessionState  m_scalp;

   // Allowance parameters (set from inputs in Init())
   int    m_mainLosing;
   int    m_mainBase;
   int    m_mainProfitable;
   int    m_scalpLosing;
   int    m_scalpBase;
   int    m_scalpProfitable;
   double m_profitThreshold;

   //-------------------------------------------------------------------
   // Derive session from current broker server hour (UTC+3)
   //-------------------------------------------------------------------
   ENUM_TRADE_SESSION CurrentSession() const
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      const int h = dt.hour;
      if(h >= 13 && h < 16) return TS_LDN_NY;
      if(h >= 7  && h < 13) return TS_LONDON;
      if(h >= 16 && h < 22) return TS_NEWYORK;
      return TS_ASIAN;
   }

   //-------------------------------------------------------------------
   // Get allowance for a lane given its current session P&L
   //-------------------------------------------------------------------
   int GetAllowance(const double pnl,
                     const int losing, const int base, const int profitable) const
   {
      if(pnl < 0.0)              return losing;
      if(pnl >= m_profitThreshold) return profitable;
      return base;
   }

public:
   CSessionTradeAllowance()
      : m_currentSession(TS_ASIAN),
        m_mainLosing(3), m_mainBase(7), m_mainProfitable(10),
        m_scalpLosing(2), m_scalpBase(5), m_scalpProfitable(7),
        m_profitThreshold(50.0)
   {
      m_main.Reset();
      m_scalp.Reset();
   }

   //-------------------------------------------------------------------
   // Init — called from OnInit()
   //-------------------------------------------------------------------
   void Init(const int mainLosing,    const int mainBase,    const int mainProfitable,
             const int scalpLosing,   const int scalpBase,   const int scalpProfitable,
             const double profitThreshold)
   {
      m_mainLosing       = mainLosing;
      m_mainBase         = mainBase;
      m_mainProfitable   = mainProfitable;
      m_scalpLosing      = scalpLosing;
      m_scalpBase        = scalpBase;
      m_scalpProfitable  = scalpProfitable;
      m_profitThreshold  = profitThreshold;
      m_currentSession   = CurrentSession();
      m_main.Reset();
      m_scalp.Reset();
   }

   //-------------------------------------------------------------------
   // Update — call once per tick from OnTick() before permission check.
   // Detects session boundary crossings and resets state automatically.
   //-------------------------------------------------------------------
   void Update()
   {
      const ENUM_TRADE_SESSION session = CurrentSession();
      if(session != m_currentSession)
      {
         // Session boundary crossed — reset both lanes
         m_currentSession = session;
         m_main.Reset();
         m_scalp.Reset();
         Print(StringFormat("SessionTradeAllowance: new session %d, counters reset",
                             (int)session));
      }
   }

   //-------------------------------------------------------------------
   // CanTradeMain — returns true if main lane is below its allowance
   //-------------------------------------------------------------------
   bool CanTradeMain() const
   {
      const int allowance = GetAllowance(m_main.closedPnLThisSession,
                                          m_mainLosing, m_mainBase, m_mainProfitable);
      return m_main.tradesThisSession < allowance;
   }

   //-------------------------------------------------------------------
   // CanTradeScalp — returns true if scalp lane is below its allowance
   //-------------------------------------------------------------------
   bool CanTradeScalp() const
   {
      const int allowance = GetAllowance(m_scalp.closedPnLThisSession,
                                          m_scalpLosing, m_scalpBase, m_scalpProfitable);
      return m_scalp.tradesThisSession < allowance;
   }

   //-------------------------------------------------------------------
   // OnMainEntryFilled — call when a main lane trade is opened
   //-------------------------------------------------------------------
   void OnMainEntryFilled()
   {
      m_main.tradesThisSession++;
   }

   //-------------------------------------------------------------------
   // OnScalpEntryFilled — call when a scalp lane trade is opened
   //-------------------------------------------------------------------
   void OnScalpEntryFilled()
   {
      m_scalp.tradesThisSession++;
   }

   //-------------------------------------------------------------------
   // OnMainTradeClosed — call from TradeTransactionHandler when a
   // main lane position closes. Adds realized P&L to session total.
   //-------------------------------------------------------------------
   void OnMainTradeClosed(const double pnl)
   {
      m_main.closedPnLThisSession += pnl;
   }

   //-------------------------------------------------------------------
   // OnScalpTradeClosed — call from TradeTransactionHandler when a
   // scalp lane position closes.
   //-------------------------------------------------------------------
   void OnScalpTradeClosed(const double pnl)
   {
      m_scalp.closedPnLThisSession += pnl;
   }

   //-------------------------------------------------------------------
   // Introspection — for dashboard/logging
   //-------------------------------------------------------------------
   int    MainTradesThisSession()  const { return m_main.tradesThisSession; }
   int    ScalpTradesThisSession() const { return m_scalp.tradesThisSession; }
   double MainSessionPnL()         const { return m_main.closedPnLThisSession; }
   double ScalpSessionPnL()        const { return m_scalp.closedPnLThisSession; }

   int MainAllowance() const
   {
      return GetAllowance(m_main.closedPnLThisSession,
                           m_mainLosing, m_mainBase, m_mainProfitable);
   }

   int ScalpAllowance() const
   {
      return GetAllowance(m_scalp.closedPnLThisSession,
                           m_scalpLosing, m_scalpBase, m_scalpProfitable);
   }

   string StatusString() const
   {
      return StringFormat(
         "Session=%d Main[%d/%d pnl=%.2f] Scalp[%d/%d pnl=%.2f]",
         (int)m_currentSession,
         m_main.tradesThisSession,  MainAllowance(),  m_main.closedPnLThisSession,
         m_scalp.tradesThisSession, ScalpAllowance(), m_scalp.closedPnLThisSession);
   }
};

#endif // INSTITUTIONALEA_SESSION_TRADE_ALLOWANCE_MQH
