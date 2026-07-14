//+------------------------------------------------------------------+
//| TradeLog.mqh                                                      |
//| InstitutionalEA v1.8.1 - complete trade lifecycle logger          |
//|                                                                   |
//| v1.8.2 fix: open-write-close per entry (eliminates file lock)    |
//| v1.8.2 fix: date-based filename — tradelog_SYMBOL_YYYYMMDD.csv   |
//|             one file per day, appends across restarts             |
//| v1.8.2: 2MB rollover retained — rolls to _1, _2 suffix same day  |
//|                                                                   |
//| Events logged:                                                     |
//|   NO_TRADE   : once per M15 bar — why no trade attempted         |
//|   ENTRY      : when order placed (ticket + mode)                  |
//|   SL_MODIFY  : when SL modified (ticket + new SL + mode)         |
//|   PROFIT_LOCK: when profit lock fires                             |
//|   EXIT       : when position closes                               |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRADELOG_MQH
#define INSTITUTIONALEA_TRADELOG_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

#define TRADELOG_MAX_BYTES  2097152   // 2MB rollover threshold

class CTradeLog
{
private:
   string   m_symbol;
   bool     m_enabled;
   datetime m_lastNoTradeBar;
   int      m_rolloverIndex;   // increments on each 2MB rollover within a day

   //-------------------------------------------------------------------
   // Date-based filename with optional rollover index
   // Day 1: tradelog_XAUUSD_20260714.csv
   // After 2MB: tradelog_XAUUSD_20260714_1.csv, _2.csv, etc.
   //-------------------------------------------------------------------
   string BuildFileName() const
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      if(m_rolloverIndex == 0)
         return StringFormat("tradelog_%s_%04d%02d%02d.csv",
                              m_symbol, dt.year, dt.mon, dt.day);
      return StringFormat("tradelog_%s_%04d%02d%02d_%d.csv",
                           m_symbol, dt.year, dt.mon, dt.day, m_rolloverIndex);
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
   // Get current file size
   //-------------------------------------------------------------------
   long CurrentFileSize() const
   {
      const string fname = BuildFileName();
      int h = FileOpen(fname, FILE_READ | FILE_CSV | FILE_ANSI |
                       FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) return 0;
      const long sz = FileSize(h);
      FileClose(h);
      return sz;
   }

   //-------------------------------------------------------------------
   // Check rollover — if current file >= 2MB, increment index
   //-------------------------------------------------------------------
   void CheckRollover()
   {
      if(CurrentFileSize() >= TRADELOG_MAX_BYTES)
      {
         m_rolloverIndex++;
         Print(StringFormat("TradeLog: 2MB reached, rolling over to %s", BuildFileName()));
         // Write header to new file immediately
         WriteHeader();
      }
   }

   //-------------------------------------------------------------------
   // Write header to current file
   //-------------------------------------------------------------------
   void WriteHeader() const
   {
      const string fname = BuildFileName();
      int h = FileOpen(fname, FILE_WRITE | FILE_CSV | FILE_ANSI |
                       FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) { Print("TradeLog: cannot create ", fname); return; }
      FileWrite(h,
         "DateTime,EventType,Symbol,EngineMode,"
         "Ticket,Volume,EntryPrice,ExitPrice,NewSL,ProfitLockLevel,"
         "PnL,Reason");
      FileClose(h);
   }

   //-------------------------------------------------------------------
   // Write one row — check rollover, open, seek to end, write, close
   //-------------------------------------------------------------------
   void WriteRow(const string eventType,
                 const int    engineMode,
                 const ulong  ticket,
                 const double volume,
                 const double entryPrice,
                 const double exitPrice,
                 const double newSL,
                 const double profitLockLevel,
                 const double pnl,
                 const string reason)
   {
      if(!m_enabled) return;

      // Check rollover before writing
      CheckRollover();

      // Write header if new file for today
      const string fname = BuildFileName();
      if(!FileHasContent(fname))
         WriteHeader();

      // Build row
      const string row = StringFormat(
         "%s,%s,%s,%d,"
         "%s,%s,%s,%s,%s,%s,"
         "%s,%s",
         TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
         eventType, m_symbol, engineMode,
         ticket > 0            ? IntegerToString((long)ticket)      : "",
         volume > 0.0          ? DoubleToString(volume, 2)          : "",
         entryPrice > 0.0      ? DoubleToString(entryPrice, 5)      : "",
         exitPrice > 0.0       ? DoubleToString(exitPrice, 5)       : "",
         newSL > 0.0           ? DoubleToString(newSL, 5)           : "",
         profitLockLevel > 0.0 ? DoubleToString(profitLockLevel, 2) : "",
         (pnl != 0.0)          ? DoubleToString(pnl, 2)             : "",
         "\"" + reason + "\""
      );

      // Append row — open, seek to end, write, close immediately
      int h = FileOpen(fname, FILE_WRITE | FILE_READ | FILE_CSV | FILE_ANSI |
                       FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) { Print("TradeLog: cannot append to ", fname); return; }
      FileSeek(h, 0, SEEK_END);
      FileWrite(h, row);
      FileClose(h);
   }

public:
   CTradeLog() : m_enabled(false), m_lastNoTradeBar(0), m_rolloverIndex(0) {}

   //-------------------------------------------------------------------
   // Init
   //-------------------------------------------------------------------
   bool Init(const string symbol, const bool enabled)
   {
      m_enabled       = enabled;
      m_symbol        = symbol;
      m_rolloverIndex = 0;
      if(!m_enabled) return true;
      Print("TradeLog: writing to ", BuildFileName(), " (open-write-close, 2MB rollover)");
      return true;
   }

   //-------------------------------------------------------------------
   // Deinit — nothing to close (file not kept open)
   //-------------------------------------------------------------------
   void Deinit() { /* no persistent handle to close */ }

   //-------------------------------------------------------------------
   // LogNoTrade — once per M15 bar
   //-------------------------------------------------------------------
   void LogNoTrade(const string reason, const int engineMode)
   {
      if(!m_enabled) return;
      const datetime curBar = iTime(m_symbol, InpEntryTF, 0);
      if(curBar == m_lastNoTradeBar) return;
      m_lastNoTradeBar = curBar;
      WriteRow("NO_TRADE", engineMode, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, reason);
   }

   //-------------------------------------------------------------------
   // LogEntry
   //-------------------------------------------------------------------
   void LogEntry(const ulong  ticket,
                 const double volume,
                 const double entryPrice,
                 const double sl,
                 const string direction,
                 const int    engineMode)
   {
      WriteRow("ENTRY", engineMode,
               ticket, volume, entryPrice, 0.0, sl, 0.0, 0.0,
               direction);
   }

   //-------------------------------------------------------------------
   // LogSLModify
   //-------------------------------------------------------------------
   void LogSLModify(const ulong  ticket,
                    const double newSL,
                    const int    engineMode)
   {
      WriteRow("SL_MODIFY", engineMode,
               ticket, 0.0, 0.0, 0.0, newSL, 0.0, 0.0,
               "SL modified");
   }

   //-------------------------------------------------------------------
   // LogProfitLock
   //-------------------------------------------------------------------
   void LogProfitLock(const ulong  ticket,
                      const double lockLevel,
                      const double newSL,
                      const int    engineMode)
   {
      WriteRow("PROFIT_LOCK", engineMode,
               ticket, 0.0, 0.0, 0.0, newSL, lockLevel, 0.0,
               StringFormat("profit locked at %.2f", lockLevel));
   }

   //-------------------------------------------------------------------
   // LogExit
   //-------------------------------------------------------------------
   void LogExit(const ulong  ticket,
                const ulong  deal,
                const double volume,
                const double entryPrice,
                const double exitPrice,
                const double pnl,
                const int    engineMode)
   {
      WriteRow("EXIT", engineMode,
               ticket, volume, entryPrice, exitPrice, 0.0, 0.0, pnl,
               "deal#" + IntegerToString((long)deal));
   }
};

#endif // INSTITUTIONALEA_TRADELOG_MQH