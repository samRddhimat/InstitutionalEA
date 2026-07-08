//+------------------------------------------------------------------+
//| SignalScorer.mqh                                                   |
//| InstitutionalEA v1.8.0 - Signal arbitration layer                 |
//|                                                                   |
//| Responsibility: evaluate TrendStrategy and/or IchimokuSignal      |
//| and return a final trade direction based on InpSignalMode.        |
//|                                                                   |
//| Signal modes:                                                      |
//|   0 = TREND_ONLY    : TrendStrategy only (existing behavior)      |
//|   1 = ICHIMOKU_ONLY : IchimokuSignal only                         |
//|   2 = BOTH_AGREE    : Both must agree on same direction           |
//|   3 = SCORE_BASED   : Score-based arbitration                     |
//|                                                                   |
//| Score-based arbitration rules (mode 3):                           |
//|   - Same direction: scores combine, trade fires                   |
//|   - Opposing direction, one scores 90+: trade the 90+ signal      |
//|   - Opposing direction, both below 90: no trade (skip)            |
//|   - TrendStrategy fixed score: 75 when signal fires               |
//|   - Ichimoku scores: 60 (near cloud) or 90 (far from cloud)       |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SIGNAL_SCORER_MQH
#define INSTITUTIONALEA_SIGNAL_SCORER_MQH

#include <InstitutionalEA/Signal/ISignalEngine.mqh>
#include <InstitutionalEA/Signal/IchimokuSignal.mqh>
#include <InstitutionalEA/Signal/MyStrategy.mqh>
#include <InstitutionalEA/Config/Inputs.mqh>

//+------------------------------------------------------------------+
//| Signal scorer result                                              |
//+------------------------------------------------------------------+
struct ScoredSignalResult
{
   ENUM_SIGNAL signal;
   int         finalScore;
   string      source;    // "TREND", "ICHIMOKU", "BOTH", "NONE"
   string      reason;

   void Clear()
   {
      signal     = SIGNAL_NONE;
      finalScore = 0;
      source     = "NONE";
      reason     = "";
   }
};

//+------------------------------------------------------------------+
//| CSignalScorer                                                      |
//+------------------------------------------------------------------+
class CSignalScorer
{
private:
   CMyStrategy      *m_trend;    // existing trend/range strategy
   CIchimokuSignal  *m_ichimoku; // new Ichimoku engine
   int               m_mode;     // InpSignalMode
   int               m_trendScore; // fixed score for TrendStrategy = 75

   //-------------------------------------------------------------------
   // Score-based arbitration logic (mode 3)
   //-------------------------------------------------------------------
   ScoredSignalResult ScoreBased(const string symbol,
                                  const ENUM_SIGNAL trendSig,
                                  const IchimokuSignalResult &ichiResult) const
   {
      ScoredSignalResult r;
      r.Clear();

      const int trendScr = (trendSig != SIGNAL_NONE) ? m_trendScore : 0;
      const int ichiScr  = ichiResult.score;
      const ENUM_SIGNAL ichiSig = ichiResult.signal;

      // Both no signal
      if(trendSig == SIGNAL_NONE && ichiSig == SIGNAL_NONE)
      {
         r.reason = "no signal from either engine";
         return r;
      }

      // Only one has signal
      if(trendSig != SIGNAL_NONE && ichiSig == SIGNAL_NONE)
      {
         r.signal     = trendSig;
         r.finalScore = trendScr;
         r.source     = "TREND";
         r.reason     = StringFormat("TrendStrategy only, score=%d", trendScr);
         return r;
      }

      if(trendSig == SIGNAL_NONE && ichiSig != SIGNAL_NONE)
      {
         r.signal     = ichiSig;
         r.finalScore = ichiScr;
         r.source     = "ICHIMOKU";
         r.reason     = StringFormat("Ichimoku only, score=%d: %s", ichiScr, ichiResult.reason);
         return r;
      }

      // Both have signals — check agreement
      if(trendSig == ichiSig)
      {
         // Same direction — combine scores
         r.signal     = trendSig;
         r.finalScore = trendScr + ichiScr;
         r.source     = "BOTH";
         r.reason     = StringFormat("Both agree %s, combined score=%d (trend=%d ichi=%d)",
                                      trendSig == SIGNAL_BUY ? "BUY" : "SELL",
                                      r.finalScore, trendScr, ichiScr);
         return r;
      }

      // Opposing direction — apply conflict resolution
      if(ichiScr >= 90)
      {
         r.signal     = ichiSig;
         r.finalScore = ichiScr;
         r.source     = "ICHIMOKU";
         r.reason     = StringFormat("Conflict: Ichimoku scores 90+ (%d), overrides TrendStrategy (%d)",
                                      ichiScr, trendScr);
         return r;
      }

      if(trendScr >= 90)
      {
         r.signal     = trendSig;
         r.finalScore = trendScr;
         r.source     = "TREND";
         r.reason     = StringFormat("Conflict: TrendStrategy scores 90+ (%d), overrides Ichimoku (%d)",
                                      trendScr, ichiScr);
         return r;
      }

      // Both below 90, opposing direction — no trade
      r.reason = StringFormat("Conflict: opposing signals, neither scores 90+ (trend=%d ichi=%d) — skip",
                               trendScr, ichiScr);
      return r;
   }

public:
   CSignalScorer() : m_trend(NULL), m_ichimoku(NULL), m_mode(0), m_trendScore(75) {}

   void Init(CMyStrategy *trend, CIchimokuSignal *ichimoku, const int mode)
   {
      m_trend    = trend;
      m_ichimoku = ichimoku;
      m_mode     = mode;
   }

   //-------------------------------------------------------------------
   // Evaluate - main entry point called from TryNewEntry each tick
   //-------------------------------------------------------------------
   ScoredSignalResult Evaluate(const string symbol)
   {
      ScoredSignalResult r;
      r.Clear();

      switch(m_mode)
      {
         //--- Mode 0: TrendStrategy only (existing behavior) ----------
         case 0:
         {
            const ENUM_SIGNAL sig = (m_trend != NULL) ? m_trend.GetSignal(symbol) : SIGNAL_NONE;
            if(sig == SIGNAL_NONE) { r.reason = "TrendStrategy: no signal"; return r; }
            r.signal     = sig;
            r.finalScore = m_trendScore;
            r.source     = "TREND";
            r.reason     = StringFormat("TrendStrategy %s, score=%d",
                                         sig == SIGNAL_BUY ? "BUY" : "SELL", m_trendScore);
            return r;
         }

         //--- Mode 1: Ichimoku only -----------------------------------
         case 1:
         {
            if(m_ichimoku == NULL) { r.reason = "Ichimoku not initialized"; return r; }
            IchimokuSignalResult ir = m_ichimoku.GetScoredSignal(symbol);
            if(ir.signal == SIGNAL_NONE) { r.reason = "Ichimoku: " + ir.reason; return r; }
            r.signal     = ir.signal;
            r.finalScore = ir.score;
            r.source     = "ICHIMOKU";
            r.reason     = ir.reason;
            return r;
         }

         //--- Mode 2: Both must agree ---------------------------------
         case 2:
         {
            const ENUM_SIGNAL trendSig = (m_trend != NULL) ? m_trend.GetSignal(symbol) : SIGNAL_NONE;
            if(trendSig == SIGNAL_NONE) { r.reason = "Mode BOTH_AGREE: TrendStrategy no signal"; return r; }

            if(m_ichimoku == NULL) { r.reason = "Ichimoku not initialized"; return r; }
            IchimokuSignalResult ir = m_ichimoku.GetScoredSignal(symbol);
            if(ir.signal == SIGNAL_NONE) { r.reason = "Mode BOTH_AGREE: Ichimoku no signal"; return r; }

            if(trendSig != ir.signal)
            {
               r.reason = StringFormat("Mode BOTH_AGREE: signals disagree (trend=%s ichi=%s) — skip",
                                        trendSig == SIGNAL_BUY ? "BUY" : "SELL",
                                        ir.signal == SIGNAL_BUY ? "BUY" : "SELL");
               return r;
            }

            r.signal     = trendSig;
            r.finalScore = m_trendScore + ir.score;
            r.source     = "BOTH";
            r.reason     = StringFormat("Mode BOTH_AGREE: %s, combined score=%d",
                                         trendSig == SIGNAL_BUY ? "BUY" : "SELL", r.finalScore);
            return r;
         }

         //--- Mode 3: Score-based arbitration -------------------------
         case 3:
         {
            const ENUM_SIGNAL trendSig = (m_trend != NULL) ? m_trend.GetSignal(symbol) : SIGNAL_NONE;

            IchimokuSignalResult ir;
            ir.Clear();
            if(m_ichimoku != NULL) ir = m_ichimoku.GetScoredSignal(symbol);

            return ScoreBased(symbol, trendSig, ir);
         }

         default:
            r.reason = "unknown signal mode";
            return r;
      }
   }

   int  GetMode()       const { return m_mode; }
   void SetMode(int m)        { m_mode = m; }
};

#endif // INSTITUTIONALEA_SIGNAL_SCORER_MQH
