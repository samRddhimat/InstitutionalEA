//+------------------------------------------------------------------+
//|                                                    Dashboard.mqh  |
//|        On-chart live readout of the EA's state.                  |
//|                                                                   |
//|  Deliberately "dumb": it takes already-formatted strings/values   |
//|  and renders them via Comment(). The EA composes what to show     |
//|  from its state machines, keeping this a pure view.              |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_DASHBOARD_MQH
#define INSTITUTIONALEA_DASHBOARD_MQH

class CDashboard
{
public:
   void Render(const double equity, const string riskStr, const string marketStr,
               const string sessionStr, const string regimeStr,
               const double portfolioRiskPct, const int openPositions,
               const string permission, const string lastSignal)
   {
      string s = "";
      s += "========  InstitutionalEA  ========\n";
      s += StringFormat("Equity     : %.2f\n", equity);
      s += "Permission : " + permission + "\n";
      s += "Risk       : " + riskStr + "\n";
      s += "Market     : " + marketStr + "\n";
      s += "Session    : " + sessionStr + "\n";
      s += "Regime     : " + regimeStr + "\n";
      s += StringFormat("Open pos   : %d   PortRisk: %.2f%%\n", openPositions, portfolioRiskPct);
      s += "Last signal: " + lastSignal + "\n";
      s += "==========================";
      Comment(s);
   }

   void Clear() { Comment(""); }
};

#endif // INSTITUTIONALEA_DASHBOARD_MQH
