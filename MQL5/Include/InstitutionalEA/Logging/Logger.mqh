//+------------------------------------------------------------------+
//|                                                       Logger.mqh  |
//|        Structured event logging (Experts tab + optional CSV).    |
//|                                                                   |
//|  Every module logs through here. The CSV writing is isolated      |
//|  inside this class -- swapping to a database later means changing  |
//|  ONLY this file, not any call site.                              |
//|                                                                   |
//|  CSV columns: time,event,symbol,type,volume,price,sl,tp,profit,   |
//|               reason                                              |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_LOGGER_MQH
#define INSTITUTIONALEA_LOGGER_MQH

class CLogger
{
private:
   bool   m_toCSV;
   int    m_handle;
   string m_file;

public:
   CLogger() { m_toCSV = false; m_handle = INVALID_HANDLE; m_file = ""; }

   void Init(const bool toCSV, const string filename)
   {
      m_toCSV = toCSV;
      m_file  = filename;
      m_handle = INVALID_HANDLE;
      if(!m_toCSV) return;

      // open for read+write (creates if missing), append at the end
      m_handle = FileOpen(m_file, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(m_handle == INVALID_HANDLE)
      {
         PrintFormat("Logger: could not open %s (err %d) -- CSV disabled", m_file, GetLastError());
         m_toCSV = false;
         return;
      }
      if(FileSize(m_handle) == 0)
         FileWrite(m_handle, "time", "event", "symbol", "type",
                   "volume", "price", "sl", "tp", "profit", "reason");
      FileSeek(m_handle, 0, SEEK_END);
   }

   void Log(const string event, const string symbol, const string type,
            const double volume, const double price, const double sl,
            const double tp, const double profit, const string reason)
   {
      const string ts = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS);

      PrintFormat("%s | %-11s %-10s %-4s vol=%.2f px=%.5f sl=%.5f tp=%.5f pnl=%.2f %s",
                  ts, event, symbol, type, volume, price, sl, tp, profit, reason);

      if(m_toCSV && m_handle != INVALID_HANDLE)
      {
         FileWrite(m_handle, ts, event, symbol, type, volume, price, sl, tp, profit, reason);
         FileFlush(m_handle);
      }
   }

   //--- convenience for non-trade events (blocks, state notes)
   void Note(const string event, const string symbol, const string reason)
   {
      Log(event, symbol, "", 0.0, 0.0, 0.0, 0.0, 0.0, reason);
   }

   void Deinit()
   {
      if(m_handle != INVALID_HANDLE)
      {
         FileClose(m_handle);
         m_handle = INVALID_HANDLE;
      }
   }
};

#endif // INSTITUTIONALEA_LOGGER_MQH
