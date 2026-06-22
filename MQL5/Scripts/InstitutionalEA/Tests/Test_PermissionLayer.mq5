//+------------------------------------------------------------------+
//|                                          Test_PermissionLayer.mq5 |
//|   Truth-table verification of the permission chokepoint.          |
//|   Builds each of the three machines into known states and checks  |
//|   the combined CanOpenNewTrade / CanManageExisting / CanCloseAll. |
//|   Fully synthetic - no live feed needed.                          |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Permission/PermissionLayer.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string label, const bool condition)
{
   if(condition) { g_pass++; PrintFormat("  PASS  %s", label); }
   else          { g_fail++; PrintFormat("  FAIL  %s", label); }
}

// --- builders that put each machine into a known state ---------------------

void MakeRiskNormal(CRiskState &rs, const datetime t)
{
   rs.InitParams(3.0, 10.0, 15.0, 20.0, 0.5);
   rs.Update(10000.0, 10000.0, t);                 // NORMAL
}
void MakeRiskSoft(CRiskState &rs, const datetime t)
{
   rs.InitParams(3.0, 10.0, 15.0, 20.0, 0.5);
   rs.Update(10000.0, 10000.0, t);
   rs.Update(8500.0, 10000.0, t);                  // dd 15% -> SOFT (open blocked, manage ok)
}
void MakeRiskHard(CRiskState &rs, const datetime t)
{
   rs.InitParams(3.0, 10.0, 15.0, 20.0, 0.5);
   rs.Update(10000.0, 10000.0, t);
   rs.Update(8000.0, 10000.0, t);                  // dd 20% -> HARD (manage off, close-all on)
}

void MakeMarketNormal(CMarketState &ms, const datetime t)
{
   ms.InitParams(2.5, 2.5, 3.0, 1.5, 1.5, 2.0, 1800, 3600);
   ms.Update(1.0, 1.0, 1.0, false, false, t);      // NORMAL
}
void MakeMarketCooldown(CMarketState &ms, const datetime t)
{
   ms.InitParams(2.5, 2.5, 3.0, 1.5, 1.5, 2.0, 1800, 3600);
   ms.Update(3.0, 1.0, 1.0, false, false, t);      // ATR spike -> COOLDOWN
}

void MakeSession(CSessionState &ss)
{
   ss.InitParamsEx(true, true, 21, 0, 23, 0, true, 20, true, 23);
}

void OnStart()
{
   Print("================ PermissionLayer truth table ================");

   CPermissionLayer perm;
   CSessionState session; MakeSession(session);

   const datetime t       = D'2026.01.05 10:00:00'; // Monday 10:00 -> session OPEN
   const datetime tClosed = D'2026.01.03 12:00:00'; // Saturday      -> session CLOSED

   // --- [A] all gates open -> can open ---
   {
      CRiskState rs;   MakeRiskNormal(rs, t);
      CMarketState ms; MakeMarketNormal(ms, t);
      Print("[A] risk=NORMAL market=NORMAL session=OPEN");
      Check("can open",        perm.CanOpenNewTrade(rs, ms, session, t));
      Check("can manage",      perm.CanManageExisting(rs));
      Check("not close-all",   !perm.CanCloseAll(rs));
      Check("gate=OPEN",       perm.BlockingGate(rs, ms, session, t) == GATE_NONE);
   }

   // --- [B] risk SOFT -> open blocked by risk, manage still ok ---
   {
      CRiskState rs;   MakeRiskSoft(rs, t);
      CMarketState ms; MakeMarketNormal(ms, t);
      Print("[B] risk=SOFT market=NORMAL session=OPEN");
      Check("cannot open",     !perm.CanOpenNewTrade(rs, ms, session, t));
      Check("can manage",      perm.CanManageExisting(rs));
      Check("gate=RISK",       perm.BlockingGate(rs, ms, session, t) == GATE_RISK);
   }

   // --- [C] market COOLDOWN -> open blocked by market, manage ok ---
   {
      CRiskState rs;   MakeRiskNormal(rs, t);
      CMarketState ms; MakeMarketCooldown(ms, t);
      Print("[C] risk=NORMAL market=COOLDOWN session=OPEN");
      Check("cannot open",     !perm.CanOpenNewTrade(rs, ms, session, t));
      Check("can manage",      perm.CanManageExisting(rs));
      Check("gate=MARKET",     perm.BlockingGate(rs, ms, session, t) == GATE_MARKET);
   }

   // --- [D] session CLOSED -> open blocked by session, manage ok ---
   {
      CRiskState rs;   MakeRiskNormal(rs, tClosed);
      CMarketState ms; MakeMarketNormal(ms, tClosed);
      Print("[D] risk=NORMAL market=NORMAL session=CLOSED (Saturday)");
      Check("cannot open",     !perm.CanOpenNewTrade(rs, ms, session, tClosed));
      Check("can manage",      perm.CanManageExisting(rs));
      Check("gate=SESSION",    perm.BlockingGate(rs, ms, session, tClosed) == GATE_SESSION);
   }

   // --- [E] risk HARD -> open off, manage off, close-all on ---
   {
      CRiskState rs;   MakeRiskHard(rs, t);
      CMarketState ms; MakeMarketNormal(ms, t);
      Print("[E] risk=HARD market=NORMAL session=OPEN");
      Check("cannot open",     !perm.CanOpenNewTrade(rs, ms, session, t));
      Check("cannot manage",   !perm.CanManageExisting(rs));
      Check("close-all on",    perm.CanCloseAll(rs));
      Check("gate=RISK",       perm.BlockingGate(rs, ms, session, t) == GATE_RISK);
   }

   // --- [F] risk priority: risk reported even when market also blocks ---
   {
      CRiskState rs;   MakeRiskSoft(rs, t);
      CMarketState ms; MakeMarketCooldown(ms, t);
      Print("[F] risk=SOFT AND market=COOLDOWN -> risk reported first");
      Check("cannot open",     !perm.CanOpenNewTrade(rs, ms, session, t));
      Check("gate=RISK first", perm.BlockingGate(rs, ms, session, t) == GATE_RISK);
   }

   PrintFormat("================ RESULT: %d passed, %d failed ================",
               g_pass, g_fail);
}
