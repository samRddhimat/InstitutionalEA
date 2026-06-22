//+------------------------------------------------------------------+
//|                                                    RiskState.mqh  |
//|         Account-level risk state machine (drawdown tiers)         |
//|                                                                   |
//|  ONE responsibility: decide the account's risk posture from       |
//|  equity vs. high-water mark, and the day's loss.                  |
//|                                                                   |
//|  Knows NOTHING about market conditions or sessions. Logic is      |
//|  fully injectable (Update takes equity/balance/time) so it can    |
//|  be unit-tested with synthetic values, with no live account.      |
//|                                                                   |
//|  Two ORTHOGONAL concerns, deliberately not collapsed into one     |
//|  enum (they can be true simultaneously):                          |
//|    - drawdown tier : NORMAL / WARNING / SOFT / HARD               |
//|    - daily lock    : on/off                                       |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_RISKSTATE_MQH
#define INSTITUTIONALEA_RISKSTATE_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

enum ENUM_DD_TIER
{
   DD_NORMAL  = 0,
   DD_WARNING = 1,   // halve risk, still trade
   DD_SOFT    = 2,   // block new trades, keep existing
   DD_HARD    = 3    // close all, disable, manual reset
};

class CRiskState
{
private:
   // thresholds (injected so tests can override)
   double m_dailyLimitPct;
   double m_warnPct;
   double m_softPct;
   double m_hardPct;
   double m_warnFactor;

   // state
   double        m_hwm;            // equity high-water mark
   double        m_dayStartEquity; // equity at start of current day
   long          m_dayStamp;       // integer day index (server time / 86400)
   bool          m_initialised;
   bool          m_hardLatched;    // HARD is sticky until manual Reset()
   ENUM_DD_TIER  m_tier;
   bool          m_dailyLock;
   double        m_ddPct;          // last computed drawdown %
   double        m_dailyLossPct;   // last computed daily loss %

   long DayIndex(const datetime t) const { return (long)(t / 86400); }

public:
   CRiskState() { ResetInternal(); InitParams(); }

   //--- configure thresholds. Call InitParams() (no args) to use Inp* values,
   //    or pass explicit values for testing.
   void InitParams(const double dailyLimitPct = -1,
                   const double warnPct        = -1,
                   const double softPct        = -1,
                   const double hardPct        = -1,
                   const double warnFactor     = -1)
   {
      m_dailyLimitPct = (dailyLimitPct < 0) ? InpDailyLossLimitPct    : dailyLimitPct;
      m_warnPct       = (warnPct       < 0) ? InpWarningDrawdownPct   : warnPct;
      m_softPct       = (softPct       < 0) ? InpSoftLockDrawdownPct  : softPct;
      m_hardPct       = (hardPct       < 0) ? InpHardLockDrawdownPct  : hardPct;
      m_warnFactor    = (warnFactor    < 0) ? InpWarningRiskFactor    : warnFactor;
   }

   void ResetInternal()
   {
      m_hwm            = 0.0;
      m_dayStartEquity = 0.0;
      m_dayStamp       = 0;
      m_initialised    = false;
      m_hardLatched    = false;
      m_tier           = DD_NORMAL;
      m_dailyLock      = false;
      m_ddPct          = 0.0;
      m_dailyLossPct   = 0.0;
   }

   //--- full manual reset (e.g. after a HARD lock has been reviewed)
   void Reset(const double equity, const datetime now)
   {
      ResetInternal();
      m_hwm            = equity;
      m_dayStartEquity = equity;
      m_dayStamp       = DayIndex(now);
      m_initialised    = true;
   }

   //--- main update. Feed live values from the EA, or synthetic ones from a test.
   void Update(const double equity, const double balance, const datetime now)
   {
      if(!m_initialised)
      {
         m_hwm            = equity;
         m_dayStartEquity = equity;
         m_dayStamp       = DayIndex(now);
         m_initialised    = true;
      }

      // new-day rollover: reset daily reference and clear daily lock
      const long d = DayIndex(now);
      if(d != m_dayStamp)
      {
         m_dayStamp       = d;
         m_dayStartEquity = equity;
         m_dailyLock      = false;
      }

      // high-water mark (peak equity)
      if(equity > m_hwm)
         m_hwm = equity;

      // drawdown vs HWM
      m_ddPct = (m_hwm > 0.0) ? (m_hwm - equity) / m_hwm * 100.0 : 0.0;

      // daily loss vs day start
      m_dailyLossPct = (m_dayStartEquity > 0.0)
                       ? (m_dayStartEquity - equity) / m_dayStartEquity * 100.0
                       : 0.0;

      // derive tier from drawdown
      if(m_ddPct >= m_hardPct)      { m_tier = DD_HARD; m_hardLatched = true; }
      else if(m_ddPct >= m_softPct) { m_tier = DD_SOFT; }
      else if(m_ddPct >= m_warnPct) { m_tier = DD_WARNING; }
      else                          { m_tier = DD_NORMAL; }

      // hard lock is sticky regardless of recovery
      if(m_hardLatched)
         m_tier = DD_HARD;

      // daily lock latches for the rest of the day once breached
      if(m_dailyLossPct >= m_dailyLimitPct)
         m_dailyLock = true;
   }

   //--- permission outputs ------------------------------------------------
   bool CanOpenNewTrade() const
   {
      if(m_hardLatched)            return false;
      if(m_tier == DD_HARD)        return false;
      if(m_tier == DD_SOFT)        return false;
      if(m_dailyLock)              return false;
      return true; // NORMAL or WARNING
   }

   bool CanManageExisting() const { return !m_hardLatched; }
   bool CanCloseAll()       const { return m_hardLatched;  }

   double RiskMultiplier() const
   {
      if(m_tier == DD_WARNING) return m_warnFactor;
      return 1.0;
   }

   //--- introspection (logging / dashboard / tests) -----------------------
   ENUM_DD_TIER Tier()          const { return m_tier; }
   bool         DailyLock()     const { return m_dailyLock; }
   bool         HardLatched()   const { return m_hardLatched; }
   double       DrawdownPct()   const { return m_ddPct; }
   double       DailyLossPct()  const { return m_dailyLossPct; }
   double       HighWaterMark() const { return m_hwm; }

   string TierString() const
   {
      switch(m_tier)
      {
         case DD_NORMAL:  return "NORMAL";
         case DD_WARNING: return "WARNING";
         case DD_SOFT:    return "SOFT_LOCK";
         case DD_HARD:    return "HARD_LOCK";
      }
      return "UNKNOWN";
   }

   string StateString() const
   {
      return StringFormat("tier=%s daily_lock=%s dd=%.2f%% daily=%.2f%% mult=%.2f",
                          TierString(),
                          (m_dailyLock ? "YES" : "no"),
                          m_ddPct, m_dailyLossPct, RiskMultiplier());
   }
};

#endif // INSTITUTIONALEA_RISKSTATE_MQH
