//+------------------------------------------------------------------+
//| IchimokuSignal.mqh                                                |
//| InstitutionalEA v1.8.0 - Ichimoku Kinko Hyo signal engine        |
//|                                                                   |
//| Responsibility: evaluate Ichimoku entry conditions and return a   |
//| scored signal. Pure logic - no order placement.                   |
//|                                                                   |
//| Multi-timeframe design (locked spec):                             |
//|   Entry TF (M15): Tenkan/Kijun crossover + Chikou free space      |
//|   Cloud TF  (H4): Price vs cloud location (direction + score)     |
//|                                                                   |
//| Signal conditions (ALL must be true to produce a signal):         |
//|   1. Tenkan/Kijun crossover on entry TF (bullish or bearish)      |
//|   2. Chikou span in free space on entry TF (not inside cloud)     |
//|   3. Price location vs H4 cloud determines direction + score:     |
//|      - Above cloud far  (>1% above): BUY,  score=90              |
//|      - Above cloud near (<=1% above): BUY,  score=60             |
//|      - Below cloud near (<=1% below): SELL, score=60             |
//|      - Below cloud far  (>1% below):  SELL, score=90             |
//|      - Inside cloud: NO SIGNAL (ambiguous, skip)                  |
//|                                                                   |
//| Scoring:                                                           |
//|   90 = strong confirmation (price well clear of cloud)            |
//|   60 = moderate confirmation (price near cloud edge)              |
//|    0 = no signal                                                   |
//|                                                                   |
//| Unit-testable: all indicator reads are injected as explicit       |
//| values rather than called directly inside signal logic functions, |
//| so synthetic values can drive tests without a live terminal.      |
//| The Init()/GetSignal() public interface handles real indicator     |
//| reads; EvaluateSignal() is the pure-logic testable core.          |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_ICHIMOKU_SIGNAL_MQH
#define INSTITUTIONALEA_ICHIMOKU_SIGNAL_MQH

#include <InstitutionalEA/Signal/ISignalEngine.mqh>

//+------------------------------------------------------------------+
//| Raw Ichimoku values for one evaluation point                      |
//| Passed explicitly so logic is testable with synthetic values      |
//+------------------------------------------------------------------+
struct IchimokuValues
{
   // Entry TF (M15) - current and previous bar
   double tenkanCur;    // Tenkan-sen current bar
   double tenkanPrev;   // Tenkan-sen previous bar
   double kijunCur;     // Kijun-sen current bar
   double kijunPrev;    // Kijun-sen previous bar
   double chikouCur;    // Chikou span current (= close shifted back 26 bars)
   double cloudTopAtChikou;   // cloud top at Chikou's position
   double cloudBottomAtChikou;// cloud bottom at Chikou's position

   // Cloud TF (H4) - for price location scoring
   double currentPrice; // current price (ask or bid)
   double cloudTopH4;   // Senkou A or B whichever is higher on H4
   double cloudBottomH4;// Senkou A or B whichever is lower on H4

   // Near/far threshold
   double nearThresholdPct; // e.g. 0.01 = 1%
};

//+------------------------------------------------------------------+
//| Signal result with score                                          |
//+------------------------------------------------------------------+
struct IchimokuSignalResult
{
   ENUM_SIGNAL signal;  // SIGNAL_BUY, SIGNAL_SELL, SIGNAL_NONE
   int         score;   // 0, 60, or 90
   string      reason;  // human-readable explanation for logging

   void Clear()
   {
      signal = SIGNAL_NONE;
      score  = 0;
      reason = "";
   }
};

//+------------------------------------------------------------------+
//| CIchimokuSignal                                                    |
//+------------------------------------------------------------------+
class CIchimokuSignal : public ISignalEngine
{
private:
   // Indicator handles
   int    m_handleEntryTF;   // Ichimoku on entry TF (M15)
   int    m_handleCloudTF;   // Ichimoku on cloud TF (H4)

   // Parameters
   ENUM_TIMEFRAMES m_entryTF;
   ENUM_TIMEFRAMES m_cloudTF;
   int    m_tenkan;
   int    m_kijun;
   int    m_senkouB;
   int    m_displacement;
   double m_nearThresholdPct;

   string m_symbol;

   //-------------------------------------------------------------------
   // Read Ichimoku values from live indicators into an IchimokuValues
   // struct. Returns false if data is unavailable.
   //-------------------------------------------------------------------
   bool ReadValues(const string symbol, IchimokuValues &v) const
   {
      v.nearThresholdPct = m_nearThresholdPct;

      // --- Entry TF: Tenkan, Kijun, Chikou --------------------------
      double tenkan[], kijun[], senkouA_entry[], senkouB_entry[], chikou[];
      ArraySetAsSeries(tenkan,        true);
      ArraySetAsSeries(kijun,         true);
      ArraySetAsSeries(senkouA_entry, true);
      ArraySetAsSeries(senkouB_entry, true);
      ArraySetAsSeries(chikou,        true);

      if(CopyBuffer(m_handleEntryTF, 0, 0, 3, tenkan)        < 3) return false;
      if(CopyBuffer(m_handleEntryTF, 1, 0, 3, kijun)         < 3) return false;
      if(CopyBuffer(m_handleEntryTF, 2, 0, 3, senkouA_entry) < 3) return false;
      if(CopyBuffer(m_handleEntryTF, 3, 0, 3, senkouB_entry) < 3) return false;
      if(CopyBuffer(m_handleEntryTF, 4, 0, 3, chikou)        < 3) return false;

      v.tenkanCur  = tenkan[0];
      v.tenkanPrev = tenkan[1];
      v.kijunCur   = kijun[0];
      v.kijunPrev  = kijun[1];
      v.chikouCur  = chikou[0];

      // Cloud at Chikou position (displacement bars back)
      double chikouCloudA[], chikouCloudB[];
      ArraySetAsSeries(chikouCloudA, true);
      ArraySetAsSeries(chikouCloudB, true);
      if(CopyBuffer(m_handleEntryTF, 2, m_displacement, 2, chikouCloudA) < 2) return false;
      if(CopyBuffer(m_handleEntryTF, 3, m_displacement, 2, chikouCloudB) < 2) return false;

      v.cloudTopAtChikou    = MathMax(chikouCloudA[0], chikouCloudB[0]);
      v.cloudBottomAtChikou = MathMin(chikouCloudA[0], chikouCloudB[0]);

      // --- Cloud TF: Senkou A and B for price location --------------
      double senkouA_cloud[], senkouB_cloud[];
      ArraySetAsSeries(senkouA_cloud, true);
      ArraySetAsSeries(senkouB_cloud, true);

      if(CopyBuffer(m_handleCloudTF, 2, 0, 2, senkouA_cloud) < 2) return false;
      if(CopyBuffer(m_handleCloudTF, 3, 0, 2, senkouB_cloud) < 2) return false;

      v.cloudTopH4    = MathMax(senkouA_cloud[0], senkouB_cloud[0]);
      v.cloudBottomH4 = MathMin(senkouA_cloud[0], senkouB_cloud[0]);

      // Current price (mid for scoring purposes)
      v.currentPrice = (SymbolInfoDouble(symbol, SYMBOL_BID) +
                        SymbolInfoDouble(symbol, SYMBOL_ASK)) / 2.0;

      return true;
   }

public:
   CIchimokuSignal()
      : m_handleEntryTF(INVALID_HANDLE), m_handleCloudTF(INVALID_HANDLE) {}

   //-------------------------------------------------------------------
   // Init - create indicator handles
   //-------------------------------------------------------------------
   bool Init(const string symbol,
             const ENUM_TIMEFRAMES entryTF, const ENUM_TIMEFRAMES cloudTF,
             const int tenkan, const int kijun, const int senkouB,
             const int displacement, const double nearThresholdPct)
   {
      m_symbol           = symbol;
      m_entryTF          = entryTF;
      m_cloudTF          = cloudTF;
      m_tenkan           = tenkan;
      m_kijun            = kijun;
      m_senkouB          = senkouB;
      m_displacement     = displacement;
      m_nearThresholdPct = nearThresholdPct;

      m_handleEntryTF = iIchimoku(symbol, entryTF, tenkan, kijun, senkouB);
      m_handleCloudTF = iIchimoku(symbol, cloudTF, tenkan, kijun, senkouB);

      if(m_handleEntryTF == INVALID_HANDLE || m_handleCloudTF == INVALID_HANDLE)
      {
         Print("IchimokuSignal: failed to create indicator handles for ", symbol);
         return false;
      }
      return true;
   }

   void Deinit()
   {
      if(m_handleEntryTF != INVALID_HANDLE) IndicatorRelease(m_handleEntryTF);
      if(m_handleCloudTF != INVALID_HANDLE) IndicatorRelease(m_handleCloudTF);
      m_handleEntryTF = INVALID_HANDLE;
      m_handleCloudTF = INVALID_HANDLE;
   }

   // Expose handles so OnInit() can attach them to the chart
   // via ChartIndicatorAdd(), making Ichimoku lines visible
   int GetEntryHandle() const { return m_handleEntryTF; }
   int GetCloudHandle()  const { return m_handleCloudTF; }

   //-------------------------------------------------------------------
   // EvaluateSignal - PURE LOGIC, fully testable with synthetic values.
   // This is the testable core — all actual signal logic lives here.
   // GetSignal() calls this after reading real indicator values.
   //-------------------------------------------------------------------
   IchimokuSignalResult EvaluateSignal(const IchimokuValues &v) const
   {
      IchimokuSignalResult result;
      result.Clear();

      // --- Condition 1: Tenkan/Kijun crossover ----------------------
      bool bullishCross = (v.tenkanPrev <= v.kijunPrev) && (v.tenkanCur > v.kijunCur);
      bool bearishCross = (v.tenkanPrev >= v.kijunPrev) && (v.tenkanCur < v.kijunCur);

      if(!bullishCross && !bearishCross)
      {
         result.reason = "no TK cross";
         return result;
      }

      // --- Condition 2: Chikou in free space ------------------------
      // Free space = Chikou is NOT inside the cloud at its position
      bool chikouFree = (v.chikouCur > v.cloudTopAtChikou) ||
                         (v.chikouCur < v.cloudBottomAtChikou);

      if(!chikouFree)
      {
         result.reason = "Chikou inside cloud (not free space)";
         return result;
      }

      // --- Condition 3: Price vs H4 cloud — direction + score ------
      if(v.currentPrice > v.cloudTopH4)
      {
         // Price above cloud — BUY territory
         double distPct = (v.currentPrice - v.cloudTopH4) / v.currentPrice;
         bool isFar = distPct > v.nearThresholdPct;

         if(bullishCross)
         {
            result.signal = SIGNAL_BUY;
            result.score  = isFar ? 90 : 60;
            result.reason = StringFormat("BUY: TK cross, Chikou free, price %.1f%% above H4 cloud (%s)",
                                          distPct * 100.0, isFar ? "FAR" : "NEAR");
         }
         else
         {
            // Bearish cross but price above cloud — conflicting, skip
            result.reason = "bearish TK cross but price above H4 cloud — conflicting";
         }
      }
      else if(v.currentPrice < v.cloudBottomH4)
      {
         // Price below cloud — SELL territory
         double distPct = (v.cloudBottomH4 - v.currentPrice) / v.currentPrice;
         bool isFar = distPct > v.nearThresholdPct;

         if(bearishCross)
         {
            result.signal = SIGNAL_SELL;
            result.score  = isFar ? 90 : 60;
            result.reason = StringFormat("SELL: TK cross, Chikou free, price %.1f%% below H4 cloud (%s)",
                                          distPct * 100.0, isFar ? "FAR" : "NEAR");
         }
         else
         {
            // Bullish cross but price below cloud — conflicting, skip
            result.reason = "bullish TK cross but price below H4 cloud — conflicting";
         }
      }
      else
      {
         // Price inside cloud — ambiguous, no trade
         result.reason = "price inside H4 cloud — no signal";
      }

      return result;
   }

   //-------------------------------------------------------------------
   // GetSignal - ISignalEngine interface implementation
   // Reads live indicator values then calls EvaluateSignal()
   //-------------------------------------------------------------------
   ENUM_SIGNAL GetSignal(const string symbol) override
   {
      IchimokuValues v;
      if(!ReadValues(symbol, v)) return SIGNAL_NONE;
      IchimokuSignalResult r = EvaluateSignal(v);
      return r.signal;
   }

   //-------------------------------------------------------------------
   // GetScoredSignal - extended interface returning score + reason
   // Called by SignalScorer for mode 1/2/3 evaluation
   //-------------------------------------------------------------------
   IchimokuSignalResult GetScoredSignal(const string symbol)
   {
      IchimokuSignalResult r;
      r.Clear();
      IchimokuValues v;
      if(!ReadValues(symbol, v)) { r.reason = "indicator data unavailable"; return r; }
      return EvaluateSignal(v);
   }

   void RefreshNow(const string symbol) { /* indicators update automatically */ }
};

#endif // INSTITUTIONALEA_ICHIMOKU_SIGNAL_MQH