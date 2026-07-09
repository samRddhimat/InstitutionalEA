//+------------------------------------------------------------------+
//| SignalDecisionLog.mqh                                             |
//| InstitutionalEA v1.8.1 - per-bar signal decision logger          |
//|                                                                   |
//| Responsibility: once per M15 bar, capture and log the exact       |
//| values both TrendStrategy and IchimokuSignal read, and what       |
//| decision each engine made. Purpose: visual chart simulation —     |
//| given a timestamp from this log, you can open the XAUUSD M15      |
//| chart at that exact bar and verify the indicator values match,    |
//| understand why a signal did or didn't fire, and compare both      |
//| engines side-by-side against actual price action.                 |
//|                                                                   |
//| Log format (CSV, one row per M15 bar):                            |
//| DateTime, Symbol, SignalMode,                                     |
//| Trend_EMADir, Trend_RSI1, Trend_RSI2,                            |
//| Trend_PullbackLong, Trend_PullbackShort, Trend_Signal,           |
//| Ichi_TenkanCur, Ichi_TenkanPrev, Ichi_KijunCur, Ichi_KijunPrev, |
//| Ichi_ChikouCur, Ichi_CloudTopChikou, Ichi_CloudBotChikou,        |
//| Ichi_Price, Ichi_CloudTop, Ichi_CloudBot,                         |
//| Ichi_Signal, Ichi_Score, Ichi_Reason,                            |
//| Scorer_Signal, Scorer_Score, Scorer_Source, Scorer_Reason        |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SIGNAL_DECISION_LOG_MQH
#define INSTITUTIONALEA_SIGNAL_DECISION_LOG_MQH

#include <InstitutionalEA/Signal/IchimokuSignal.mqh>
#include <InstitutionalEA/Signal/SignalScorer.mqh>

//+------------------------------------------------------------------+
//| CSignalDecisionLog                                                 |
//+------------------------------------------------------------------+
class CSignalDecisionLog
{
private:
   int      m_fileHandle;
   string   m_fileName;
   datetime m_lastBar;
   bool     m_enabled;

   //-------------------------------------------------------------------
   // Build filename: SignalDecisions_SYMBOL_YYYYMMDD_HHMMSS.csv
   //-------------------------------------------------------------------
   string BuildFileName(const string symbol)
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      return StringFormat("SignalDecisions_%s_%04d%02d%02d_%02d%02d%02d.csv",
                          symbol, dt.year, dt.mon, dt.day,
                          dt.hour, dt.min, dt.sec);
   }

   //-------------------------------------------------------------------
   // Write CSV header row
   //-------------------------------------------------------------------
   void WriteHeader()
   {
      const string header =
         "DateTime,Symbol,SignalMode,"
         "Trend_EMADir,Trend_RSI1,Trend_RSI2,"
         "Trend_PullbackLong,Trend_PullbackShort,Trend_Signal,"
         "Ichi_TenkanCur,Ichi_TenkanPrev,Ichi_KijunCur,Ichi_KijunPrev,"
         "Ichi_ChikouCur,Ichi_CloudTopChikou,Ichi_CloudBotChikou,"
         "Ichi_Price,Ichi_CloudTop,Ichi_CloudBot,"
         "Ichi_Signal,Ichi_Score,Ichi_Reason,"
         "Scorer_Signal,Scorer_Score,Scorer_Source,Scorer_Reason";
      FileWrite(m_fileHandle, header);
      FileFlush(m_fileHandle);
   }

   //-------------------------------------------------------------------
   // Escape commas/quotes in a string field for CSV safety
   //-------------------------------------------------------------------
   string CSVEscape(const string s)
   {
      string result = s;
      StringReplace(result, "\"", "\"\"");
      return "\"" + result + "\"";
   }

public:
   CSignalDecisionLog() : m_fileHandle(INVALID_HANDLE), m_lastBar(0), m_enabled(false) {}

   //-------------------------------------------------------------------
   // Init — open log file and write header
   //-------------------------------------------------------------------
   bool Init(const string symbol, const bool enabled)
   {
      m_enabled = enabled;
      if(!m_enabled) return true;

      m_fileName   = BuildFileName(symbol);
      m_fileHandle = FileOpen(m_fileName, FILE_WRITE | FILE_CSV | FILE_ANSI);
      if(m_fileHandle == INVALID_HANDLE)
      {
         Print("SignalDecisionLog: failed to open file ", m_fileName);
         return false;
      }
      WriteHeader();
      Print("SignalDecisionLog: writing to ", m_fileName);
      return true;
   }

   //-------------------------------------------------------------------
   // Deinit — close file
   //-------------------------------------------------------------------
   void Deinit()
   {
      if(m_fileHandle != INVALID_HANDLE)
      {
         FileClose(m_fileHandle);
         m_fileHandle = INVALID_HANDLE;
      }
   }

   //-------------------------------------------------------------------
   // Evaluate — call once per tick from OnTick(). Internally gates to
   // once per M15 bar using iTime() bar-change detection, same pattern
   // as the existing DIAG heartbeat.
   //
   // Parameters passed in explicitly so this class stays decoupled from
   // live indicator reads — the caller gathers what it has already
   // computed this tick and passes it in.
   //
   // trendDir     : CTrendFilter::Direction() result (+1/-1/0)
   // trendRSI1    : RSI value at last closed bar
   // trendRSI2    : RSI value at prior bar
   // trendSignal  : what TrendStrategy.Evaluate() returned
   // ichiValues   : the IchimokuValues struct (populated by IchimokuSignal)
   // ichiResult   : the IchimokuSignalResult (scored signal + reason)
   // scoredResult : the final ScoredSignalResult from SignalScorer
   // signalMode   : InpSignalMode
   //-------------------------------------------------------------------
   void Evaluate(const string   symbol,
                 const datetime now,
                 const int      trendDir,
                 const double   trendRSI1,
                 const double   trendRSI2,
                 const ENUM_SIGNAL trendSignal,
                 const IchimokuValues   &ichiValues,
                 const IchimokuSignalResult &ichiResult,
                 const ScoredSignalResult   &scoredResult,
                 const int      signalMode)
   {
      if(!m_enabled || m_fileHandle == INVALID_HANDLE) return;

      // Gate to once per M15 bar
      const datetime curBar = iTime(symbol, InpEntryTF, 0);
      if(curBar == m_lastBar) return;
      m_lastBar = curBar;

      // Format the row
      const string row = StringFormat(
         "%s,%s,%d,"
         "%d,%.2f,%.2f,"
         "%.2f,%.2f,%s,"
         "%.5f,%.5f,%.5f,%.5f,"
         "%.5f,%.5f,%.5f,"
         "%.5f,%.5f,%.5f,"
         "%s,%d,%s,"
         "%s,%d,%s,%s",
         // DateTime, Symbol, SignalMode
         TimeToString(curBar, TIME_DATE | TIME_SECONDS),
         symbol,
         signalMode,
         // TrendStrategy values
         trendDir,
         trendRSI1,
         trendRSI2,
         InpTrendRSIPullbackLong,
         InpTrendRSIPullbackShort,
         SignalToString(trendSignal),
         // Ichimoku values
         ichiValues.tenkanCur,
         ichiValues.tenkanPrev,
         ichiValues.kijunCur,
         ichiValues.kijunPrev,
         ichiValues.chikouCur,
         ichiValues.cloudTopAtChikou,
         ichiValues.cloudBottomAtChikou,
         ichiValues.currentPrice,
         ichiValues.cloudTop,
         ichiValues.cloudBottom,
         // Ichimoku result
         SignalToString(ichiResult.signal),
         ichiResult.score,
         CSVEscape(ichiResult.reason),
         // Scorer result
         SignalToString(scoredResult.signal),
         scoredResult.finalScore,
         scoredResult.source,
         CSVEscape(scoredResult.reason)
      );

      FileWrite(m_fileHandle, row);
      FileFlush(m_fileHandle);
   }
};

#endif // INSTITUTIONALEA_SIGNAL_DECISION_LOG_MQH
