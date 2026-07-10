//+------------------------------------------------------------------+
//| TradeLog.mqh                                                      |
//| InstitutionalEA v1.8.1 - complete trade lifecycle logger          |
//|                                                                   |
//| Logs every significant trading event to a rolling CSV file:       |
//|   NO_TRADE  : once per M15 bar — why no trade was attempted       |
//|   ENTRY     : immediately when order is placed (ticket + mode)    |
//|   SL_MODIFY : when stop-loss is modified (ticket + new SL + mode) |
//|   PROFIT_LOCK: when profit lock fires (ticket + locked level)     |
//|   EXIT      : when position closes (ticket, vol, entry, exit, PnL)|
//|                                                                   |
//| File naming: tradelog_SYMBOL_YYYYMMDD_HHMMSS.csv                 |
//| Rollover: when file reaches 2MB, closes current file and opens    |
//| a new one with the same naming format (timestamp = rollover time) |
//|                                                                   |
//| All events include engine mode (InpSignalMode 0-3) so you can    |
//| filter by which signal engine was active when the event fired.    |
//|                                                                   |
//| Usage:                                                             |
//|   Init()         — call from OnInit()                             |
//|   Deinit()       — call from OnDeinit()                           |
//|   LogNoTrade()   — call once per M15 bar from OnTick()            |
//|   LogEntry()     — call after g_exec.Open() succeeds              |
//|   LogSLModify()  — call after g_exec.ModifyStop() succeeds        |
//|   LogProfitLock()— call when profit lock level changes            |
//|   LogExit()      — call from TradeTransactionHandler on close     |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_TRADELOG_MQH
#define INSTITUTIONALEA_TRADELOG_MQH

#include <InstitutionalEA/Config/Inputs.mqh>

#define TRADELOG_MAX_BYTES  2097152   // 2MB rollover threshold

//+------------------------------------------------------------------+
//| CTradeLog                                                          |
//+------------------------------------------------------------------+
class CTradeLog
{
private:
   int      m_handle;
   string   m_symbol;
   bool     m_enabled;
   datetime m_lastNoTradeBar;  // gate for once-per-bar NO_TRADE logging

   //-------------------------------------------------------------------
   // Build filename
   //-------------------------------------------------------------------
   string BuildFileName()
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      return StringFormat("tradelog_%s_%04d%02d%02d_%02d%02d%02d.csv",
                          m_symbol,
                          dt.year, dt.mon, dt.day,
                          dt.hour, dt.min, dt.sec);
   }

   //-------------------------------------------------------------------
   // Open a new file and write header
   //-------------------------------------------------------------------
   bool OpenFile()
   {
      const string fname = BuildFileName();
      m_handle = FileOpen(fname, FILE_WRITE | FILE_CSV | FILE_ANSI);
      if(m_handle == INVALID_HANDLE)
      {
         Print("TradeLog: failed to open file ", fname);
         return false;
      }
      // Write header
      FileWrite(m_handle,
         "DateTime,EventType,Symbol,EngineMode,"
         "Ticket,Volume,EntryPrice,ExitPrice,NewSL,ProfitLockLevel,"
         "PnL,Reason");
      FileFlush(m_handle);
      Print("TradeLog: writing to ", fname);
      return true;
   }

   //-------------------------------------------------------------------
   // Check file size and rollover if >= 2MB
   //-------------------------------------------------------------------
   void CheckRollover()
   {
      if(m_handle == INVALID_HANDLE) return;
      if(FileTell(m_handle) >= TRADELOG_MAX_BYTES)
      {
         FileClose(m_handle);
         m_handle = INVALID_HANDLE;
         Print("TradeLog: 2MB reached, rolling over to new file");
         OpenFile();
      }
   }

   //-------------------------------------------------------------------
   // Write one CSV row — all fields, empty string for unused ones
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
      if(!m_enabled || m_handle == INVALID_HANDLE) return;
      CheckRollover();

      const string row = StringFormat(
         "%s,%s,%s,%d,"
         "%s,%s,%s,%s,%s,%s,"
         "%s,%s",
         TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
         eventType,
         m_symbol,
         engineMode,
         // ticket (blank if 0)
         ticket > 0 ? IntegerToString((long)ticket) : "",
         // volume (blank if 0)
         volume > 0.0 ? DoubleToString(volume, 2) : "",
         // entry price (blank if 0)
         entryPrice > 0.0 ? DoubleToString(entryPrice, 5) : "",
         // exit price (blank if 0)
         exitPrice > 0.0 ? DoubleToString(exitPrice, 5) : "",
         // new SL (blank if 0)
         newSL > 0.0 ? DoubleToString(newSL, 5) : "",
         // profit lock level (blank if 0)
         profitLockLevel > 0.0 ? DoubleToString(profitLockLevel, 2) : "",
         // pnl (blank if 0, but show negative)
         (pnl != 0.0) ? DoubleToString(pnl, 2) : "",
         // reason — wrap in quotes for CSV safety
         "\"" + reason + "\""
      );

      FileWrite(m_handle, row);
      FileFlush(m_handle);
   }

public:
   CTradeLog() : m_handle(INVALID_HANDLE), m_enabled(false), m_lastNoTradeBar(0) {}

   //-------------------------------------------------------------------
   // Init
   //-------------------------------------------------------------------
   bool Init(const string symbol, const bool enabled)
   {
      m_enabled = enabled;
      m_symbol  = symbol;
      if(!m_enabled) return true;
      return OpenFile();
   }

   //-------------------------------------------------------------------
   // Deinit
   //-------------------------------------------------------------------
   void Deinit()
   {
      if(m_handle != INVALID_HANDLE)
      {
         FileClose(m_handle);
         m_handle = INVALID_HANDLE;
      }
   }

   //-------------------------------------------------------------------
   // LogNoTrade — once per M15 bar, why no trade was attempted
   // Call from OnTick() diagnostic block (already bar-gated there)
   //-------------------------------------------------------------------
   void LogNoTrade(const string reason, const int engineMode)
   {
      if(!m_enabled) return;

      // Gate to once per M15 bar
      const datetime curBar = iTime(m_symbol, InpEntryTF, 0);
      if(curBar == m_lastNoTradeBar) return;
      m_lastNoTradeBar = curBar;

      WriteRow("NO_TRADE", engineMode,
               0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
               reason);
   }

   //-------------------------------------------------------------------
   // LogEntry — call immediately after a successful g_exec.Open()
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
   // LogSLModify — call after a successful g_exec.ModifyStop()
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
   // LogProfitLock — call when profit lock level is set/updated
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
   // LogExit — call from TradeTransactionHandler on DEAL_ENTRY_OUT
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
