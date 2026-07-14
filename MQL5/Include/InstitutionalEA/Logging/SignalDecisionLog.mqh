//+------------------------------------------------------------------+
//| SignalDecisionLog.mqh                                             |
//| InstitutionalEA v1.8.1 - per-bar signal decision logger          |
//|                                                                   |
//| v1.8.2 fix: open-write-close per entry (eliminates file lock)    |
//| v1.8.2 fix: date-based filename — one file per day, appends      |
//|             across EA restarts/reattaches                         |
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

class CSignalDecisionLog
{
private:
   datetime m_lastBar;
   bool     m_enabled;
   string   m_symbol;

   //-------------------------------------------------------------------
   // Date-based filename — one file per calendar day
   //-------------------------------------------------------------------
   string BuildFileName() const
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      return StringFormat("SignalDecisions_%s_%04d%02d%02d.csv",
                          m_symbol, dt.year, dt.mon, dt.day);
   }

   //-------------------------------------------------------------------
   // Check if file exists and has content
   //-------------------------------------------------------------------
   bool FileHasContent(const string fname) const
   {
      int h = FileOpen(fname, FILE_READ | FILE_CSV | FILE_ANSI |
                       FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) return false;
      const bool hasContent = (FileSize(h) > 0);
      FileClose(h);
      return hasContent;
   }

   //-------------------------------------------------------------------
   // Escape commas/quotes in a string field for CSV safety
   //-------------------------------------------------------------------
   string CSVEscape(const string s) const
   {
      string result = s;
      StringReplace(result, "\"", "\"\"");
      return "\"" + result + "\"";
   }

   //-------------------------------------------------------------------
   // Write one row — open, seek to end, write, close immediately
   //-------------------------------------------------------------------
   void WriteRow(const string row) const
   {
      if(!m_enabled) return;
      const string fname = BuildFileName();

      // Write header if new file for today
      if(!FileHasContent(fname))
      {
         int h = FileOpen(fname, FILE_WRITE | FILE_CSV | FILE_ANSI |
                          FILE_SHARE_READ | FILE_SHARE_WRITE);
         if(h == INVALID_HANDLE) { Print("SignalDecisionLog: cannot create ", fname); return; }
         FileWrite(h,
            "DateTime,Symbol,SignalMode,"
            "Trend_EMADir,Trend_RSI1,Trend_RSI2,"
            "Trend_PullbackLong,Trend_PullbackShort,Trend_Signal,"
            "Ichi_TenkanCur,Ichi_TenkanPrev,Ichi_KijunCur,Ichi_KijunPrev,"
            "Ichi_ChikouCur,Ichi_CloudTopChikou,Ichi_CloudBotChikou,"
            "Ichi_Price,Ichi_CloudTop,Ichi_CloudBot,"
            "Ichi_Signal,Ichi_Score,Ichi_Reason,"
            "Scorer_Signal,Scorer_Score,Scorer_Source,Scorer_Reason");
         FileClose(h);
      }

      // Append row
      int h = FileOpen(fname, FILE_WRITE | FILE_READ | FILE_CSV | FILE_ANSI |
                       FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) { Print("SignalDecisionLog: cannot append to ", fname); return; }
      FileSeek(h, 0, SEEK_END);
      FileWrite(h, row);
      FileClose(h);
   }

public:
   CSignalDecisionLog() : m_lastBar(0), m_enabled(false) {}

   bool Init(const string symbol, const bool enabled)
   {
      m_enabled = enabled;
      m_symbol  = symbol;
      if(!m_enabled) return true;
      Print("SignalDecisionLog: writing to ", BuildFileName(), " (open-write-close per entry)");
      return true;
   }

   void Deinit() { /* nothing to close */ }

   void Evaluate(const string      symbol,
                 const datetime    now,
                 const int         trendDir,
                 const double      trendRSI1,
                 const double      trendRSI2,
                 const ENUM_SIGNAL trendSignal,
                 const IchimokuValues       &ichiValues,
                 const IchimokuSignalResult &ichiResult,
                 const ScoredSignalResult   &scoredResult,
                 const int         signalMode)
   {
      if(!m_enabled) return;

      // Gate to once per M15 bar
      const datetime curBar = iTime(symbol, InpEntryTF, 0);
      if(curBar == m_lastBar) return;
      m_lastBar = curBar;

      const string row = StringFormat(
         "%s,%s,%d,"
         "%d,%.2f,%.2f,"
         "%.2f,%.2f,%s,"
         "%.5f,%.5f,%.5f,%.5f,"
         "%.5f,%.5f,%.5f,"
         "%.5f,%.5f,%.5f,"
         "%s,%d,%s,"
         "%s,%d,%s,%s",
         TimeToString(curBar, TIME_DATE | TIME_SECONDS),
         symbol, signalMode,
         trendDir, trendRSI1, trendRSI2,
         InpTrendRSIPullbackLong, InpTrendRSIPullbackShort,
         SignalToString(trendSignal),
         ichiValues.tenkanCur, ichiValues.tenkanPrev,
         ichiValues.kijunCur,  ichiValues.kijunPrev,
         ichiValues.chikouCur,
         ichiValues.cloudTopAtChikou, ichiValues.cloudBottomAtChikou,
         ichiValues.currentPrice,
         ichiValues.cloudTop, ichiValues.cloudBottom,
         SignalToString(ichiResult.signal),
         ichiResult.score,
         CSVEscape(ichiResult.reason),
         SignalToString(scoredResult.signal),
         scoredResult.finalScore,
         scoredResult.source,
         CSVEscape(scoredResult.reason));

      WriteRow(row);
   }
};

#endif // INSTITUTIONALEA_SIGNAL_DECISION_LOG_MQH