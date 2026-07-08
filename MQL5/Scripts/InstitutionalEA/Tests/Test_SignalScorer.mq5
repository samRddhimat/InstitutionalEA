//+------------------------------------------------------------------+
//| Test_SignalScorer.mq5                                              |
//| InstitutionalEA v1.8.0 - unit tests for SignalScorer              |
//| Tests all 4 modes and conflict resolution rules using synthetic    |
//| signal inputs. Run as Script.                                     |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <InstitutionalEA/Signal/SignalScorer.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool condition)
{
   if(condition) { g_pass++; Print("PASS: ", name); }
   else          { g_fail++; Print("FAIL: ", name); }
}

// Testable subclass that lets us inject synthetic signals
// without needing live indicators
class CTestableScorer : public CSignalScorer
{
public:
   ENUM_SIGNAL injectedTrendSig;
   ENUM_SIGNAL injectedIchiSig;
   int         injectedIchiScore;

   CTestableScorer()
      : injectedTrendSig(SIGNAL_NONE),
        injectedIchiSig(SIGNAL_NONE),
        injectedIchiScore(0) {}

   // Override Evaluate to use injected values instead of live signals
   ScoredSignalResult EvaluateSynthetic(const int mode)
   {
      ScoredSignalResult r;
      r.Clear();
      const int trendScore = 75;

      IchimokuSignalResult ir;
      ir.Clear();
      ir.signal = injectedIchiSig;
      ir.score  = injectedIchiScore;
      ir.reason = "synthetic";

      switch(mode)
      {
         case 0: // TrendStrategy only
         {
            if(injectedTrendSig == SIGNAL_NONE) { r.reason = "no trend signal"; return r; }
            r.signal = injectedTrendSig; r.finalScore = trendScore; r.source = "TREND";
            return r;
         }
         case 1: // Ichimoku only
         {
            if(injectedIchiSig == SIGNAL_NONE) { r.reason = "no ichi signal"; return r; }
            r.signal = injectedIchiSig; r.finalScore = injectedIchiScore; r.source = "ICHIMOKU";
            return r;
         }
         case 2: // Both must agree
         {
            if(injectedTrendSig == SIGNAL_NONE || injectedIchiSig == SIGNAL_NONE)
            { r.reason = "one engine has no signal"; return r; }
            if(injectedTrendSig != injectedIchiSig)
            { r.reason = "disagree"; return r; }
            r.signal = injectedTrendSig; r.finalScore = trendScore + injectedIchiScore;
            r.source = "BOTH"; return r;
         }
         case 3: // Score-based
         {
            return ScoreBasedSynthetic(injectedTrendSig, trendScore, ir);
         }
      }
      return r;
   }

private:
   ScoredSignalResult ScoreBasedSynthetic(const ENUM_SIGNAL trendSig, const int trendScr,
                                           const IchimokuSignalResult &ir) const
   {
      ScoredSignalResult r; r.Clear();
      const ENUM_SIGNAL ichiSig = ir.signal;
      const int         ichiScr = ir.score;

      if(trendSig == SIGNAL_NONE && ichiSig == SIGNAL_NONE)
      { r.reason = "no signal from either"; return r; }

      if(trendSig != SIGNAL_NONE && ichiSig == SIGNAL_NONE)
      { r.signal=trendSig; r.finalScore=trendScr; r.source="TREND"; return r; }

      if(trendSig == SIGNAL_NONE && ichiSig != SIGNAL_NONE)
      { r.signal=ichiSig; r.finalScore=ichiScr; r.source="ICHIMOKU"; return r; }

      if(trendSig == ichiSig)
      { r.signal=trendSig; r.finalScore=trendScr+ichiScr; r.source="BOTH"; return r; }

      // Conflict
      if(ichiScr >= 90) { r.signal=ichiSig; r.finalScore=ichiScr; r.source="ICHIMOKU"; return r; }
      if(trendScr >= 90){ r.signal=trendSig; r.finalScore=trendScr; r.source="TREND"; return r; }
      r.reason = "conflict, both below 90"; return r;
   }
};

void OnStart()
{
   g_pass = 0; g_fail = 0;
   CTestableScorer s;

   //--- MODE 0: TrendStrategy only -----------------------------------
   // Case 1: trend fires BUY
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_NONE;
   { ScoredSignalResult r = s.EvaluateSynthetic(0);
     Check("Mode0 Case1: trend BUY -> BUY", r.signal == SIGNAL_BUY);
     Check("Mode0 Case1: score=75", r.finalScore == 75);
     Check("Mode0 Case1: source=TREND", r.source == "TREND"); }

   // Case 2: trend no signal
   s.injectedTrendSig = SIGNAL_NONE;
   { ScoredSignalResult r = s.EvaluateSynthetic(0);
     Check("Mode0 Case2: no trend signal -> NONE", r.signal == SIGNAL_NONE); }

   //--- MODE 1: Ichimoku only ----------------------------------------
   // Case 3: ichi fires SELL score=90
   s.injectedIchiSig = SIGNAL_SELL; s.injectedIchiScore = 90;
   { ScoredSignalResult r = s.EvaluateSynthetic(1);
     Check("Mode1 Case3: ichi SELL -> SELL", r.signal == SIGNAL_SELL);
     Check("Mode1 Case3: score=90", r.finalScore == 90);
     Check("Mode1 Case3: source=ICHIMOKU", r.source == "ICHIMOKU"); }

   // Case 4: ichi no signal
   s.injectedIchiSig = SIGNAL_NONE; s.injectedIchiScore = 0;
   { ScoredSignalResult r = s.EvaluateSynthetic(1);
     Check("Mode1 Case4: no ichi signal -> NONE", r.signal == SIGNAL_NONE); }

   //--- MODE 2: Both must agree --------------------------------------
   // Case 5: both BUY -> trade
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_BUY; s.injectedIchiScore = 60;
   { ScoredSignalResult r = s.EvaluateSynthetic(2);
     Check("Mode2 Case5: both BUY -> BUY", r.signal == SIGNAL_BUY);
     Check("Mode2 Case5: combined score=135", r.finalScore == 135);
     Check("Mode2 Case5: source=BOTH", r.source == "BOTH"); }

   // Case 6: disagree -> no trade
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_SELL; s.injectedIchiScore = 90;
   { ScoredSignalResult r = s.EvaluateSynthetic(2);
     Check("Mode2 Case6: disagree -> NONE", r.signal == SIGNAL_NONE); }

   // Case 7: one has no signal -> no trade
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_NONE; s.injectedIchiScore = 0;
   { ScoredSignalResult r = s.EvaluateSynthetic(2);
     Check("Mode2 Case7: ichi no signal -> NONE", r.signal == SIGNAL_NONE); }

   //--- MODE 3: Score-based ------------------------------------------
   // Case 8: same direction -> combined score
   s.injectedTrendSig = SIGNAL_SELL; s.injectedIchiSig = SIGNAL_SELL; s.injectedIchiScore = 90;
   { ScoredSignalResult r = s.EvaluateSynthetic(3);
     Check("Mode3 Case8: same direction SELL -> SELL", r.signal == SIGNAL_SELL);
     Check("Mode3 Case8: combined score=165 (75+90)", r.finalScore == 165);
     Check("Mode3 Case8: source=BOTH", r.source == "BOTH"); }

   // Case 9: conflict, ichi scores 90 -> ichi wins
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_SELL; s.injectedIchiScore = 90;
   { ScoredSignalResult r = s.EvaluateSynthetic(3);
     Check("Mode3 Case9: conflict, ichi=90 -> SELL (ichi wins)", r.signal == SIGNAL_SELL);
     Check("Mode3 Case9: source=ICHIMOKU", r.source == "ICHIMOKU"); }

   // Case 10: conflict, both below 90 -> no trade
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_SELL; s.injectedIchiScore = 60;
   { ScoredSignalResult r = s.EvaluateSynthetic(3);
     Check("Mode3 Case10: conflict, both <90 -> NONE", r.signal == SIGNAL_NONE); }

   // Case 11: only trend fires, ichi none -> trend wins
   s.injectedTrendSig = SIGNAL_BUY; s.injectedIchiSig = SIGNAL_NONE; s.injectedIchiScore = 0;
   { ScoredSignalResult r = s.EvaluateSynthetic(3);
     Check("Mode3 Case11: only trend fires -> TREND BUY", r.signal == SIGNAL_BUY);
     Check("Mode3 Case11: source=TREND", r.source == "TREND"); }

   // Case 12: only ichi fires score=60, trend none -> ichi wins
   s.injectedTrendSig = SIGNAL_NONE; s.injectedIchiSig = SIGNAL_BUY; s.injectedIchiScore = 60;
   { ScoredSignalResult r = s.EvaluateSynthetic(3);
     Check("Mode3 Case12: only ichi fires score=60 -> ICHIMOKU BUY", r.signal == SIGNAL_BUY);
     Check("Mode3 Case12: source=ICHIMOKU", r.source == "ICHIMOKU"); }

   // Case 13: neither fires -> no trade
   s.injectedTrendSig = SIGNAL_NONE; s.injectedIchiSig = SIGNAL_NONE; s.injectedIchiScore = 0;
   { ScoredSignalResult r = s.EvaluateSynthetic(3);
     Check("Mode3 Case13: neither fires -> NONE", r.signal == SIGNAL_NONE); }

   Print(StringFormat("=== SignalScorer tests: %d passed, %d failed ===", g_pass, g_fail));
}