//+------------------------------------------------------------------+
//|                                                  MarketState.mqh  |
//|        Execution-quality / news state machine (NORMAL/COOLDOWN)   |
//|                                                                   |
//|  ONE responsibility: given the current market-quality metrics,    |
//|  decide whether the EA is allowed to enter trades right now.      |
//|                                                                   |
//|  Knows NOTHING about how the metrics are computed. Update() takes  |
//|  ratios + flags as inputs (live from filters in production,       |
//|  synthetic in tests) so the timing/hysteresis logic is fully      |
//|  unit-testable with no live feed.                                 |
//|                                                                   |
//|  Triggers are PARALLEL, not a ladder: any one forces COOLDOWN.    |
//|  Clearing requires BOTH (a) the cooldown timer has expired AND    |
//|  (b) every metric has fallen below its stricter re-arm threshold. |
//|  The gap between trigger and re-arm is hysteresis -> no flapping. |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_MARKETSTATE_MQH
#define INSTITUTIONALEA_MARKETSTATE_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

enum ENUM_MARKET_STATE
{
   MS_NORMAL   = 0,
   MS_COOLDOWN = 1
};

enum ENUM_COOLDOWN_REASON
{
   CR_NONE             = 0,
   CR_NEWS             = 1,
   CR_SLIPPAGE         = 2,
   CR_VOL_SPIKE        = 3,
   CR_CANDLE_EXPANSION = 4,
   CR_SPREAD_ANOMALY   = 5
};

class CMarketState
{
private:
   // trigger thresholds
   double m_maxATR, m_maxSpread, m_maxCandle;
   // re-arm thresholds (stricter)
   double m_reArmATR, m_reArmSpread, m_reArmCandle;
   // durations
   int    m_cooldownSec, m_newsCooldownSec;

   // state
   ENUM_MARKET_STATE    m_state;
   ENUM_COOLDOWN_REASON m_reason;
   datetime             m_cooldownUntil;

   int DurationFor(const ENUM_COOLDOWN_REASON r) const
   {
      return (r == CR_NEWS) ? m_newsCooldownSec : m_cooldownSec;
   }

public:
   CMarketState()
   {
      m_state         = MS_NORMAL;
      m_reason        = CR_NONE;
      m_cooldownUntil = 0;
      InitParams();
   }

   //--- pass nothing to use Inp* values, or explicit values for testing
   void InitParams(const double maxATR        = -1, const double maxSpread     = -1,
                   const double maxCandle      = -1, const double reArmATR      = -1,
                   const double reArmSpread    = -1, const double reArmCandle   = -1,
                   const int    cooldownSec    = -1, const int    newsCooldownSec = -1)
   {
      m_maxATR          = (maxATR        < 0) ? InpMaxATRRatio        : maxATR;
      m_maxSpread       = (maxSpread     < 0) ? InpMaxSpreadRatio     : maxSpread;
      m_maxCandle       = (maxCandle     < 0) ? InpMaxCandleRatio     : maxCandle;
      m_reArmATR        = (reArmATR      < 0) ? InpReArmATRRatio      : reArmATR;
      m_reArmSpread     = (reArmSpread   < 0) ? InpReArmSpreadRatio   : reArmSpread;
      m_reArmCandle     = (reArmCandle   < 0) ? InpReArmCandleRatio   : reArmCandle;
      m_cooldownSec     = (cooldownSec   < 0) ? InpCooldownSeconds    : cooldownSec;
      m_newsCooldownSec = (newsCooldownSec < 0) ? InpNewsCooldownSeconds : newsCooldownSec;
   }

   //--- main update. Feed live metrics from the filters, or synthetic in tests.
   //    Any metric the caller can't supply yet should be passed as "calm"
   //    (ratio 1.0, flags false) so it never triggers.
   void Update(const double atrRatio, const double spreadRatio, const double candleRatio,
               const bool slippageShock, const bool newsActive, const datetime now)
   {
      // which triggers are currently active (using the TRIGGER thresholds)
      const bool tNews   = newsActive;
      const bool tSlip   = slippageShock;
      const bool tVol    = (atrRatio    > m_maxATR);
      const bool tCandle = (candleRatio > m_maxCandle);
      const bool tSpread = (spreadRatio > m_maxSpread);
      const bool anyTrigger = (tNews || tSlip || tVol || tCandle || tSpread);

      // reason of the highest-priority active trigger
      ENUM_COOLDOWN_REASON activeReason = CR_NONE;
      if(tNews)        activeReason = CR_NEWS;
      else if(tSlip)   activeReason = CR_SLIPPAGE;
      else if(tVol)    activeReason = CR_VOL_SPIKE;
      else if(tCandle) activeReason = CR_CANDLE_EXPANSION;
      else if(tSpread) activeReason = CR_SPREAD_ANOMALY;

      if(m_state == MS_NORMAL)
      {
         if(anyTrigger)
         {
            m_state         = MS_COOLDOWN;
            m_reason        = activeReason;
            m_cooldownUntil = now + DurationFor(activeReason);
         }
         return;
      }

      // --- already in COOLDOWN ---
      // while a trigger is still active, push the clock forward (the timer only
      // starts counting down once conditions calm) and refresh the reason.
      if(anyTrigger)
      {
         m_reason = activeReason;
         const datetime extended = now + DurationFor(activeReason);
         if(extended > m_cooldownUntil)
            m_cooldownUntil = extended;
      }

      // clear only when BOTH the timer has expired AND every metric is below
      // its stricter re-arm threshold AND no discrete trigger is active.
      const bool timerExpired = (now >= m_cooldownUntil);
      const bool calm = (atrRatio    < m_reArmATR)    &&
                        (spreadRatio < m_reArmSpread) &&
                        (candleRatio < m_reArmCandle) &&
                        (!slippageShock) && (!newsActive);

      if(timerExpired && calm)
      {
         m_state  = MS_NORMAL;
         m_reason = CR_NONE;
      }
   }

   //--- permission output -------------------------------------------------
   bool CanEnter() const { return m_state == MS_NORMAL; }

   //--- introspection -----------------------------------------------------
   ENUM_MARKET_STATE    State()         const { return m_state; }
   ENUM_COOLDOWN_REASON Reason()        const { return m_reason; }
   datetime             CooldownUntil() const { return m_cooldownUntil; }

   string ReasonString() const
   {
      switch(m_reason)
      {
         case CR_NONE:             return "NONE";
         case CR_NEWS:             return "NEWS";
         case CR_SLIPPAGE:         return "SLIPPAGE";
         case CR_VOL_SPIKE:        return "VOL_SPIKE";
         case CR_CANDLE_EXPANSION: return "CANDLE_EXPANSION";
         case CR_SPREAD_ANOMALY:   return "SPREAD_ANOMALY";
      }
      return "UNKNOWN";
   }

   string StateString() const
   {
      return StringFormat("state=%s reason=%s until=%s",
                          (m_state == MS_NORMAL ? "NORMAL" : "COOLDOWN"),
                          ReasonString(),
                          TimeToString(m_cooldownUntil, TIME_DATE | TIME_SECONDS));
   }
};

#endif // INSTITUTIONALEA_MARKETSTATE_MQH
