//+------------------------------------------------------------------+
//|                                              PermissionLayer.mqh  |
//|        The single chokepoint that combines all three machines     |
//|                                                                   |
//|  This is the ONLY file that reads RiskState + MarketState +       |
//|  SessionState together. Every other module stays ignorant of the  |
//|  other two -- which is what makes each independently testable and |
//|  every gate decision traceable to exactly one cause.              |
//|                                                                   |
//|  Rules (from the agreed spec):                                    |
//|    CanOpenNewTrade  = Risk allows  AND Market NORMAL AND Session OPEN
//|    CanManageExisting= Risk not HARD-locked (always manage/trail/exit
//|                       regardless of market/session)               |
//|    CanCloseAll      = Risk HARD-locked (emergency flatten)        |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_PERMISSIONLAYER_MQH
#define INSTITUTIONALEA_PERMISSIONLAYER_MQH

#include <InstitutionalEA/Risk/RiskState.mqh>
#include <InstitutionalEA/Market/MarketState.mqh>
#include <InstitutionalEA/Session/SessionState.mqh>

enum ENUM_BLOCK_GATE
{
   GATE_NONE    = 0,   // not blocked
   GATE_RISK    = 1,
   GATE_MARKET  = 2,
   GATE_SESSION = 3
};

class CPermissionLayer
{
public:
   //--- new entries require all three gates open
   bool CanOpenNewTrade(CRiskState &risk, CMarketState &market,
                        CSessionState &session, const datetime now)
   {
      return risk.CanOpenNewTrade()
          && market.CanEnter()
          && session.IsOpen(now);
   }

   //--- managing existing positions depends on risk only (never market/session)
   bool CanManageExisting(CRiskState &risk) { return risk.CanManageExisting(); }

   //--- emergency flatten flag
   bool CanCloseAll(CRiskState &risk) { return risk.CanCloseAll(); }

   //--- which gate vetoed a new entry (for logging / dashboard).
   //    Risk is reported first as it is the most serious.
   ENUM_BLOCK_GATE BlockingGate(CRiskState &risk, CMarketState &market,
                                CSessionState &session, const datetime now)
   {
      if(!risk.CanOpenNewTrade()) return GATE_RISK;
      if(!market.CanEnter())      return GATE_MARKET;
      if(!session.IsOpen(now))    return GATE_SESSION;
      return GATE_NONE;
   }

   string BlockingGateString(CRiskState &risk, CMarketState &market,
                             CSessionState &session, const datetime now)
   {
      switch(BlockingGate(risk, market, session, now))
      {
         case GATE_NONE:    return "OPEN";
         case GATE_RISK:    return "BLOCKED_RISK";
         case GATE_MARKET:  return "BLOCKED_MARKET";
         case GATE_SESSION: return "BLOCKED_SESSION";
      }
      return "UNKNOWN";
   }
};

#endif // INSTITUTIONALEA_PERMISSIONLAYER_MQH
