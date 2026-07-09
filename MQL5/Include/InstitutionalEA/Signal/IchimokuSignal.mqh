//+------------------------------------------------------------------+
//| IchimokuSignal.mqh                                                |
//| InstitutionalEA v1.8.1 - Ichimoku Kinko Hyo signal engine        |
//|                                                                   |
//| REVISED v1.8.1: switched from multi-timeframe (M15 entry + H4    |
//| cloud) to SINGLE timeframe (M15 only). The H4 cloud introduced   |
//| a lag problem — H4 cloud reflected conditions up to 8 days old,  |
//| causing Ichimoku to point the wrong direction during fast         |
//| reversals. Single M15 keeps all components (TK cross, Chikou,    |
//| cloud) on the same timeframe as the entry decision.               |
//|                                                                   |
//| Signal conditions (ALL must be true to produce a signal):         |
//|   1. Tenkan/Kijun crossover on M15 (bullish or bearish)          |
//|   2. Chikou span in free space on M15 (not inside cloud)         |
//|   3. Price location vs M15 cloud — direction + score:            |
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
//| Unit-testable: EvaluateSignal() takes injected IchimokuValues     |
//| so synthetic values can drive tests without a live terminal.      |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_ICHIMOKU_SIGNAL_MQH
#define INSTITUTIONALEA_ICHIMOKU_SIGNAL_MQH

#include <InstitutionalEA/Signal/ISignalEngine.mqh>

//+------------------------------------------------------------------+
//| Raw Ichimoku values for one evaluation point                      |
//+------------------------------------------------------------------+
struct IchimokuValues
{
   // M15 Tenkan/Kijun - current and previous bar
   double tenkanCur;
   double tenkanPrev;
   double kijunCur;
   double kijunPrev;

   // M15 Chikou span and cloud at Chikou's position
   double chikouCur;
   double cloudTopAtChikou;
   double cloudBottomAtChikou;

   // M15 cloud at current bar - for price location scoring
   double currentPrice;
   double cloudTop;    // MathMax(SenkouA, SenkouB) at current bar
   double cloudBottom; // MathMin(SenkouA, SenkouB) at current bar

   // Near/far threshold
   double nearThresholdPct; // e.g. 0.01 = 1%
};

//+------------------------------------------------------------------+
//| Signal result with score                                          |
//+------------------------------------------------------------------+
struct IchimokuSignalResult
{
   ENUM_SIGNAL signal;
   int         score;
   string      reason;

   void Clear()
   {
      signal = SIGNAL_NONE;
      score  = 0;
      reason = "";
   }
};

//+------------------------------------------------------------------+
//| CIchimokuSignal - single timeframe M15                            |
//+------------------------------------------------------------------+
class CIchimokuSignal : public ISignalEngine
{
private:
   int             m_handle;          // single Ichimoku handle (M15)
   ENUM_TIMEFRAMES m_tf;              // M15
   int             m_tenkan;
   int             m_kijun;
   int             m_senkouB;
   int             m_displacement;
   double          m_nearThresholdPct;
   string          m_symbol;

   //-------------------------------------------------------------------
   // Read all Ichimoku values from the single M15 handle
   //-------------------------------------------------------------------
   bool ReadValues(const string symbol, IchimokuValues &v) const
   {
      v.nearThresholdPct = m_nearThresholdPct;

      double tenkan[], kijun[], senkouA[], senkouB[], chikou[];
      ArraySetAsSeries(tenkan,  true);
      ArraySetAsSeries(kijun,   true);
      ArraySetAsSeries(senkouA, true);
      ArraySetAsSeries(senkouB, true);
      ArraySetAsSeries(chikou,  true);

      if(CopyBuffer(m_handle, 0, 0, 3, tenkan)  < 3) return false;
      if(CopyBuffer(m_handle, 1, 0, 3, kijun)   < 3) return false;
      if(CopyBuffer(m_handle, 2, 0, 3, senkouA) < 3) return false;
      if(CopyBuffer(m_handle, 3, 0, 3, senkouB) < 3) return false;
      if(CopyBuffer(m_handle, 4, 0, 3, chikou)  < 3) return false;

      // TK cross values
      v.tenkanCur  = tenkan[0];
      v.tenkanPrev = tenkan[1];
      v.kijunCur   = kijun[0];
      v.kijunPrev  = kijun[1];

      // Chikou value
      v.chikouCur  = chikou[0];

      // Cloud at Chikou's position (displacement bars back)
      double chikouA[], chikouB[];
      ArraySetAsSeries(chikouA, true);
      ArraySetAsSeries(chikouB, true);
      if(CopyBuffer(m_handle, 2, m_displacement, 2, chikouA) < 2) return false;
      if(CopyBuffer(m_handle, 3, m_displacement, 2, chikouB) < 2) return false;
      v.cloudTopAtChikou    = MathMax(chikouA[0], chikouB[0]);
      v.cloudBottomAtChikou = MathMin(chikouA[0], chikouB[0]);

      // Cloud at current bar for price location scoring
      v.cloudTop    = MathMax(senkouA[0], senkouB[0]);
      v.cloudBottom = MathMin(senkouA[0], senkouB[0]);

      // Current mid price
      v.currentPrice = (SymbolInfoDouble(symbol, SYMBOL_BID) +
                        SymbolInfoDouble(symbol, SYMBOL_ASK)) / 2.0;

      return true;
   }

public:
   CIchimokuSignal() : m_handle(INVALID_HANDLE) {}

   //-------------------------------------------------------------------
   // Init - single TF, no cloud TF parameter
   //-------------------------------------------------------------------
   bool Init(const string symbol,
             const ENUM_TIMEFRAMES tf,
             const int tenkan, const int kijun, const int senkouB,
             const int displacement, const double nearThresholdPct)
   {
      m_symbol           = symbol;
      m_tf               = tf;
      m_tenkan           = tenkan;
      m_kijun            = kijun;
      m_senkouB          = senkouB;
      m_displacement     = displacement;
      m_nearThresholdPct = nearThresholdPct;

      m_handle = iIchimoku(symbol, tf, tenkan, kijun, senkouB);
      if(m_handle == INVALID_HANDLE)
      {
         Print("IchimokuSignal: failed to create handle for ", symbol);
         return false;
      }
      return true;
   }

   void Deinit()
   {
      if(m_handle != INVALID_HANDLE) IndicatorRelease(m_handle);
      m_handle = INVALID_HANDLE;
   }

   // Expose handle for ChartIndicatorAdd() in OnInit()
   int GetHandle() const { return m_handle; }

   //-------------------------------------------------------------------
   // EvaluateSignal - pure logic, testable with synthetic values
   //-------------------------------------------------------------------
   IchimokuSignalResult EvaluateSignal(const IchimokuValues &v) const
   {
      IchimokuSignalResult result;
      result.Clear();

      // Condition 1: Tenkan/Kijun crossover
      bool bullishCross = (v.tenkanPrev <= v.kijunPrev) && (v.tenkanCur > v.kijunCur);
      bool bearishCross = (v.tenkanPrev >= v.kijunPrev) && (v.tenkanCur < v.kijunCur);

      if(!bullishCross && !bearishCross)
      {
         result.reason = "no TK cross";
         return result;
      }

      // Condition 2: Chikou in free space (not inside cloud at its position)
      bool chikouFree = (v.chikouCur > v.cloudTopAtChikou) ||
                         (v.chikouCur < v.cloudBottomAtChikou);
      if(!chikouFree)
      {
         result.reason = "Chikou inside cloud (not free space)";
         return result;
      }

      // Condition 3: Price vs M15 cloud — direction + score
      if(v.currentPrice > v.cloudTop)
      {
         double distPct = (v.currentPrice - v.cloudTop) / v.currentPrice;
         bool isFar = distPct > v.nearThresholdPct;

         if(bullishCross)
         {
            result.signal = SIGNAL_BUY;
            result.score  = isFar ? 90 : 60;
            result.reason = StringFormat("BUY: TK cross, Chikou free, price %.2f%% above M15 cloud (%s)",
                                          distPct * 100.0, isFar ? "FAR" : "NEAR");
         }
         else
         {
            result.reason = "bearish TK cross but price above cloud — conflicting";
         }
      }
      else if(v.currentPrice < v.cloudBottom)
      {
         double distPct = (v.cloudBottom - v.currentPrice) / v.currentPrice;
         bool isFar = distPct > v.nearThresholdPct;

         if(bearishCross)
         {
            result.signal = SIGNAL_SELL;
            result.score  = isFar ? 90 : 60;
            result.reason = StringFormat("SELL: TK cross, Chikou free, price %.2f%% below M15 cloud (%s)",
                                          distPct * 100.0, isFar ? "FAR" : "NEAR");
         }
         else
         {
            result.reason = "bullish TK cross but price below cloud — conflicting";
         }
      }
      else
      {
         result.reason = "price inside M15 cloud — no signal";
      }

      return result;
   }

   ENUM_SIGNAL GetSignal(const string symbol) override
   {
      IchimokuValues v;
      if(!ReadValues(symbol, v)) return SIGNAL_NONE;
      return EvaluateSignal(v).signal;
   }

   IchimokuSignalResult GetScoredSignal(const string symbol)
   {
      IchimokuSignalResult r;
      r.Clear();
      IchimokuValues v;
      if(!ReadValues(symbol, v)) { r.reason = "indicator data unavailable"; return r; }
      return EvaluateSignal(v);
   }

   // Returns both raw values AND scored result in one call —
   // used by SignalDecisionLog to capture what the engine actually read
   IchimokuSignalResult GetScoredSignalWithValues(const string symbol, IchimokuValues &outValues)
   {
      IchimokuSignalResult r;
      r.Clear();
      if(!ReadValues(symbol, outValues)) { r.reason = "indicator data unavailable"; return r; }
      return EvaluateSignal(outValues);
   }

   void RefreshNow(const string symbol) { /* indicators update automatically */ }
};

#endif // INSTITUTIONALEA_ICHIMOKU_SIGNAL_MQH