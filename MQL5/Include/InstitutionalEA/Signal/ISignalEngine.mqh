//+------------------------------------------------------------------+
//|                                               ISignalEngine.mqh   |
//|        Interface every strategy implements.                       |
//|                                                                   |
//|  The rest of the EA depends ONLY on this interface, never on a    |
//|  concrete strategy. Swapping strategies (or swapping the regime   |
//|  router for a single strategy) touches nothing else in the EA --  |
//|  which is what lets you A/B strategies with the risk engine held  |
//|  constant.                                                        |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_ISIGNALENGINE_MQH
#define INSTITUTIONALEA_ISIGNALENGINE_MQH

enum ENUM_SIGNAL
{
   SIGNAL_NONE = 0,
   SIGNAL_BUY  = 1,
   SIGNAL_SELL = 2
};

//--- abstract base: concrete strategies override GetSignal()
class ISignalEngine
{
public:
   virtual ENUM_SIGNAL GetSignal(const string symbol) = 0;
   virtual string      Name() const { return "Signal"; }
   virtual void        Deinit()     { }
};

string SignalToString(const ENUM_SIGNAL s)
{
   switch(s)
   {
      case SIGNAL_BUY:  return "BUY";
      case SIGNAL_SELL: return "SELL";
   }
   return "NONE";
}

#endif // INSTITUTIONALEA_ISIGNALENGINE_MQH
