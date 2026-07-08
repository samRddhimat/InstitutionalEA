//+------------------------------------------------------------------+
//| Test_IchimokuSignal.mq5                                           |
//| InstitutionalEA v1.8.0 - synthetic unit tests for IchimokuSignal  |
//| Tests EvaluateSignal() directly with injected values —            |
//| no live indicators needed. Run as Script.                         |
//+------------------------------------------------------------------+
#property script_show_inputs
#include <InstitutionalEA/Signal/IchimokuSignal.mqh>

int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool condition)
{
   if(condition) { g_pass++; Print("PASS: ", name); }
   else          { g_fail++; Print("FAIL: ", name); }
}

// Helper: build a default IchimokuValues with sane fill-ins
IchimokuValues MakeValues(const double tenkanCur,  const double tenkanPrev,
                           const double kijunCur,   const double kijunPrev,
                           const double chikouCur,
                           const double cloudTopChikou, const double cloudBotChikou,
                           const double price,
                           const double cloudTopH4, const double cloudBotH4,
                           const double threshold = 0.01)
{
   IchimokuValues v;
   v.tenkanCur          = tenkanCur;
   v.tenkanPrev         = tenkanPrev;
   v.kijunCur           = kijunCur;
   v.kijunPrev          = kijunPrev;
   v.chikouCur          = chikouCur;
   v.cloudTopAtChikou   = cloudTopChikou;
   v.cloudBottomAtChikou= cloudBotChikou;
   v.currentPrice       = price;
   v.cloudTopH4         = cloudTopH4;
   v.cloudBottomH4      = cloudBotH4;
   v.nearThresholdPct   = threshold;
   return v;
}

void OnStart()
{
   g_pass = 0; g_fail = 0;
   CIchimokuSignal sig;

   //--- Case 1: Bullish TK cross, Chikou free, price FAR above H4 cloud -> BUY score=90
   {
      // Tenkan crossed above Kijun (prev: T<=K, cur: T>K)
      // Chikou above cloud at its position (free space)
      // Price 2% above H4 cloud top (far > 1%)
      IchimokuValues v = MakeValues(
         105.0, 99.0,   // tenkan cur/prev
         100.0, 100.0,  // kijun cur/prev (cross: prev T<=K, cur T>K)
         3400.0,        // chikou
         3300.0, 3280.0, // cloud at chikou pos (chikou above = free)
         3380.0,        // current price
         3310.0, 3290.0, // H4 cloud (price 3380 is 2.1% above 3310 top)
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case1: BUY signal on bullish cross + price far above H4 cloud", r.signal == SIGNAL_BUY);
      Check("Case1: score=90 (far from cloud)", r.score == 90);
   }

   //--- Case 2: Bullish TK cross, Chikou free, price NEAR above H4 cloud -> BUY score=60
   {
      IchimokuValues v = MakeValues(
         105.0, 99.0,
         100.0, 100.0,
         3400.0,
         3300.0, 3280.0,
         3315.0,         // price only 0.15% above cloud top 3310 (near < 1%)
         3310.0, 3290.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case2: BUY signal on bullish cross + price near above H4 cloud", r.signal == SIGNAL_BUY);
      Check("Case2: score=60 (near cloud)", r.score == 60);
   }

   //--- Case 3: Bearish TK cross, Chikou free, price FAR below H4 cloud -> SELL score=90
   {
      IchimokuValues v = MakeValues(
         95.0, 101.0,   // tenkan: prev above kijun, cur below (bearish cross)
         100.0, 100.0,
         3100.0,        // chikou
         3200.0, 3180.0, // cloud at chikou (chikou 3100 below = free)
         3050.0,        // price 2% below cloud bottom 3110
         3130.0, 3110.0, // H4 cloud
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case3: SELL signal on bearish cross + price far below H4 cloud", r.signal == SIGNAL_SELL);
      Check("Case3: score=90 (far from cloud)", r.score == 90);
   }

   //--- Case 4: Bearish TK cross, Chikou free, price NEAR below H4 cloud -> SELL score=60
   {
      IchimokuValues v = MakeValues(
         95.0, 101.0,
         100.0, 100.0,
         3100.0,
         3200.0, 3180.0,
         3108.0,         // price 0.18% below cloud bottom 3110 (near)
         3130.0, 3110.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case4: SELL signal on bearish cross + price near below H4 cloud", r.signal == SIGNAL_SELL);
      Check("Case4: score=60 (near cloud)", r.score == 60);
   }

   //--- Case 5: No TK cross -> no signal
   {
      IchimokuValues v = MakeValues(
         100.0, 99.0,   // tenkan above kijun both bars — no cross
         98.0,  97.0,
         3400.0,
         3300.0, 3280.0,
         3380.0,
         3310.0, 3290.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case5: no signal when no TK cross", r.signal == SIGNAL_NONE);
      Check("Case5: score=0", r.score == 0);
   }

   //--- Case 6: TK cross but Chikou inside cloud -> no signal
   {
      IchimokuValues v = MakeValues(
         105.0, 99.0,
         100.0, 100.0,
         3295.0,        // chikou INSIDE cloud (between 3280 and 3300)
         3300.0, 3280.0, // cloud at chikou pos
         3380.0,
         3310.0, 3290.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case6: no signal when Chikou inside cloud", r.signal == SIGNAL_NONE);
   }

   //--- Case 7: Bullish cross but price INSIDE H4 cloud -> no signal
   {
      IchimokuValues v = MakeValues(
         105.0, 99.0,
         100.0, 100.0,
         3400.0,
         3300.0, 3280.0,
         3320.0,        // price INSIDE H4 cloud (between 3310 and 3330)
         3330.0, 3310.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case7: no signal when price inside H4 cloud", r.signal == SIGNAL_NONE);
   }

   //--- Case 8: Bullish cross but price BELOW H4 cloud -> conflicting, no signal
   {
      IchimokuValues v = MakeValues(
         105.0, 99.0,   // bullish cross
         100.0, 100.0,
         3400.0,
         3300.0, 3280.0,
         3050.0,        // price below cloud — conflicts with bullish cross
         3130.0, 3110.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case8: no signal when bullish cross conflicts with price below cloud",
            r.signal == SIGNAL_NONE);
   }

   //--- Case 9: Bearish cross but price ABOVE H4 cloud -> conflicting, no signal
   {
      IchimokuValues v = MakeValues(
         95.0, 101.0,   // bearish cross
         100.0, 100.0,
         3100.0,
         3200.0, 3180.0,
         3380.0,        // price above cloud — conflicts with bearish cross
         3310.0, 3290.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case9: no signal when bearish cross conflicts with price above cloud",
            r.signal == SIGNAL_NONE);
   }

   //--- Case 10: Near/far boundary - exactly at threshold (1%) -> near
   {
      // Price = 3310, cloud top = 3310 * (1-0.01) = 3277? No:
      // Price 1% above cloud top: price = cloudTop * 1.01
      // At exactly 1%: distPct = 0.01 which is NOT > 0.01 -> near (score=60)
      double cloudTop = 3310.0;
      double price    = cloudTop * 1.01; // exactly 1% above
      IchimokuValues v = MakeValues(
         105.0, 99.0,
         100.0, 100.0,
         3400.0,
         3300.0, 3280.0,
         price,
         cloudTop, 3290.0,
         0.01);
      IchimokuSignalResult r = sig.EvaluateSignal(v);
      Check("Case10: exactly at 1% threshold is NEAR (score=60, not 90)",
            r.score == 60);
   }

   Print(StringFormat("=== IchimokuSignal tests: %d passed, %d failed ===", g_pass, g_fail));
}
