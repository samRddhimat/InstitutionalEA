//+------------------------------------------------------------------+
//|                                              IndicatorCache.mqh   |
//|        Handle cache for indicators, keyed by symbol/tf/params.    |
//|                                                                   |
//|  Creating an indicator handle every tick leaks resources; this    |
//|  caches one handle per unique (symbol, timeframe, indicator,      |
//|  params) combination and serves cached reads. Used by the trend   |
//|  filter, regime feed, and both strategies.                        |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_INDICATORCACHE_MQH
#define INSTITUTIONALEA_INDICATORCACHE_MQH

class CIndicatorCache
{
private:
   string m_keys[];
   int    m_handles[];

   int Find(const string key) const
   {
      for(int i = 0; i < ArraySize(m_keys); i++)
         if(m_keys[i] == key) return m_handles[i];
      return INVALID_HANDLE;
   }

   int Store(const string key, const int handle)
   {
      const int sz = ArraySize(m_keys);
      ArrayResize(m_keys, sz + 1);
      ArrayResize(m_handles, sz + 1);
      m_keys[sz]    = key;
      m_handles[sz] = handle;
      return handle;
   }

public:
   int MA(const string symbol, const ENUM_TIMEFRAMES tf, const int period,
          const ENUM_MA_METHOD method, const ENUM_APPLIED_PRICE applied)
   {
      const string key = symbol + "|" + IntegerToString(tf) + "|MA|" +
                         IntegerToString(period) + "|" + IntegerToString(method) +
                         "|" + IntegerToString(applied);
      int h = Find(key);
      if(h != INVALID_HANDLE) return h;
      h = iMA(symbol, tf, period, 0, method, applied);
      if(h == INVALID_HANDLE) return INVALID_HANDLE;
      return Store(key, h);
   }

   int ADX(const string symbol, const ENUM_TIMEFRAMES tf, const int period)
   {
      const string key = symbol + "|" + IntegerToString(tf) + "|ADX|" +
                         IntegerToString(period);
      int h = Find(key);
      if(h != INVALID_HANDLE) return h;
      h = iADX(symbol, tf, period);
      if(h == INVALID_HANDLE) return INVALID_HANDLE;
      return Store(key, h);
   }

   int RSI(const string symbol, const ENUM_TIMEFRAMES tf, const int period,
           const ENUM_APPLIED_PRICE applied)
   {
      const string key = symbol + "|" + IntegerToString(tf) + "|RSI|" +
                         IntegerToString(period) + "|" + IntegerToString(applied);
      int h = Find(key);
      if(h != INVALID_HANDLE) return h;
      h = iRSI(symbol, tf, period, applied);
      if(h == INVALID_HANDLE) return INVALID_HANDLE;
      return Store(key, h);
   }

   int Bands(const string symbol, const ENUM_TIMEFRAMES tf, const int period,
             const double deviation, const ENUM_APPLIED_PRICE applied)
   {
      const string key = symbol + "|" + IntegerToString(tf) + "|BB|" +
                         IntegerToString(period) + "|" + DoubleToString(deviation, 2) +
                         "|" + IntegerToString(applied);
      int h = Find(key);
      if(h != INVALID_HANDLE) return h;
      h = iBands(symbol, tf, period, 0, deviation, applied);
      if(h == INVALID_HANDLE) return INVALID_HANDLE;
      return Store(key, h);
   }

   //--- read one buffer value at a shift (shift 1 = last CLOSED bar).
   //    Returns EMPTY_VALUE if unavailable.
   double Value(const int handle, const int buffer, const int shift)
   {
      if(handle == INVALID_HANDLE) return EMPTY_VALUE;
      double b[];
      if(CopyBuffer(handle, buffer, shift, 1, b) < 1) return EMPTY_VALUE;
      return b[0];
   }

   void ReleaseAll()
   {
      for(int i = 0; i < ArraySize(m_handles); i++)
         if(m_handles[i] != INVALID_HANDLE)
            IndicatorRelease(m_handles[i]);
      ArrayResize(m_keys, 0);
      ArrayResize(m_handles, 0);
   }
};

#endif // INSTITUTIONALEA_INDICATORCACHE_MQH
