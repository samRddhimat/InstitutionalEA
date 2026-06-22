//+------------------------------------------------------------------+
//|                                                 SessionState.mqh  |
//|        Time-of-week trading permission (OPEN / CLOSED)            |
//|                                                                   |
//|  ONE responsibility: given the current server time, decide        |
//|  whether NEW entries are allowed. Policy: trade all sessions but  |
//|  skip low-liquidity periods (daily rollover window, late Friday,  |
//|  thin Sunday open, Saturday).                                     |
//|                                                                   |
//|  Governs ENTRIES ONLY. Managing/closing existing positions is     |
//|  never blocked here -- you must always be able to exit. The       |
//|  permission layer wires this into CanOpenNewTrade() only.         |
//|                                                                   |
//|  Time is injected (TimeCurrent() live, synthetic in tests) so the |
//|  window logic is unit-testable with no live feed.                 |
//|                                                                   |
//|  NOTE: all hours are BROKER SERVER TIME (often GMT+2/+3).         |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SESSIONSTATE_MQH
#define INSTITUTIONALEA_SESSIONSTATE_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

enum ENUM_SESSION_STATE
{
   SS_OPEN   = 0,
   SS_CLOSED = 1
};

enum ENUM_SESSION_REASON
{
   SR_OPEN           = 0,
   SR_WEEKEND        = 1,   // Saturday
   SR_SUNDAY_EARLY   = 2,   // before Sunday open hour
   SR_FRIDAY_LATE    = 3,   // at/after Friday cutoff
   SR_LOW_LIQUIDITY  = 4    // inside the daily low-liquidity window
};

class CSessionState
{
private:
   bool m_use;
   bool m_blockLowLiq;
   bool m_blockFri;
   bool m_blockSun;
   int  m_lowStartMin;   // minutes-of-day
   int  m_lowEndMin;     // minutes-of-day (exclusive)
   int  m_friCutHour;
   int  m_sunOpenHour;

   ENUM_SESSION_REASON m_lastReason;

   bool InLowLiqWindow(const int minOfDay) const
   {
      if(m_lowStartMin == m_lowEndMin) return false;     // zero-length -> disabled
      if(m_lowStartMin <  m_lowEndMin)
         return (minOfDay >= m_lowStartMin && minOfDay < m_lowEndMin);
      // window wraps past midnight
      return (minOfDay >= m_lowStartMin || minOfDay < m_lowEndMin);
   }

public:
   CSessionState() { InitParams(); m_lastReason = SR_OPEN; }

   //--- use Inp* values
   void InitParams()
   {
      m_use         = InpUseSessionFilter;
      m_blockLowLiq = InpBlockLowLiquidity;
      m_blockFri    = InpBlockFridayLate;
      m_blockSun    = InpBlockSundayOpen;
      m_lowStartMin = InpLowLiqStartHour * 60 + InpLowLiqStartMinute;
      m_lowEndMin   = InpLowLiqEndHour   * 60 + InpLowLiqEndMinute;
      m_friCutHour  = InpFridayCutoffHour;
      m_sunOpenHour = InpSundayOpenHour;
   }

   //--- explicit values for testing
   void InitParamsEx(const bool use, const bool blockLowLiq,
                     const int lowStartHour, const int lowStartMin,
                     const int lowEndHour,   const int lowEndMin,
                     const bool blockFri, const int friCutHour,
                     const bool blockSun, const int sunOpenHour)
   {
      m_use         = use;
      m_blockLowLiq = blockLowLiq;
      m_blockFri    = blockFri;
      m_blockSun    = blockSun;
      m_lowStartMin = lowStartHour * 60 + lowStartMin;
      m_lowEndMin   = lowEndHour   * 60 + lowEndMin;
      m_friCutHour  = friCutHour;
      m_sunOpenHour = sunOpenHour;
   }

   //--- evaluate state at a given server time
   ENUM_SESSION_STATE Evaluate(const datetime now)
   {
      if(!m_use) { m_lastReason = SR_OPEN; return SS_OPEN; }

      MqlDateTime st;
      TimeToStruct(now, st);
      const int dow      = st.day_of_week;          // 0=Sun .. 6=Sat
      const int minOfDay = st.hour * 60 + st.min;

      // Saturday: fully closed
      if(dow == 6) { m_lastReason = SR_WEEKEND; return SS_CLOSED; }

      // Sunday before the configured open hour: thin re-open, skip
      if(dow == 0 && m_blockSun && st.hour < m_sunOpenHour)
      { m_lastReason = SR_SUNDAY_EARLY; return SS_CLOSED; }

      // Friday at/after the cutoff: liquidity fading into the weekend
      if(dow == 5 && m_blockFri && st.hour >= m_friCutHour)
      { m_lastReason = SR_FRIDAY_LATE; return SS_CLOSED; }

      // daily low-liquidity window (rollover / session handover)
      if(m_blockLowLiq && InLowLiqWindow(minOfDay))
      { m_lastReason = SR_LOW_LIQUIDITY; return SS_CLOSED; }

      m_lastReason = SR_OPEN;
      return SS_OPEN;
   }

   bool IsOpen(const datetime now) { return Evaluate(now) == SS_OPEN; }

   ENUM_SESSION_REASON LastReason() const { return m_lastReason; }

   string ReasonString() const
   {
      switch(m_lastReason)
      {
         case SR_OPEN:          return "OPEN";
         case SR_WEEKEND:       return "CLOSED_WEEKEND";
         case SR_SUNDAY_EARLY:  return "CLOSED_SUNDAY_EARLY";
         case SR_FRIDAY_LATE:   return "CLOSED_FRIDAY_LATE";
         case SR_LOW_LIQUIDITY: return "CLOSED_LOW_LIQUIDITY";
      }
      return "UNKNOWN";
   }
};

#endif // INSTITUTIONALEA_SESSIONSTATE_MQH
