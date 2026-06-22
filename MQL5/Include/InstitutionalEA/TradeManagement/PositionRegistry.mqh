//+------------------------------------------------------------------+
//|                                             PositionRegistry.mqh  |
//|        Per-ticket memory the platform doesn't keep for us.        |
//|                                                                   |
//|  Trade management needs each position's ORIGINAL risk distance     |
//|  and volume (to compute R-multiples and partial sizes) plus       |
//|  whether the partial / break-even steps already happened. MT5      |
//|  stores none of that on the position, so we track it here.        |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_POSITIONREGISTRY_MQH
#define INSTITUTIONALEA_POSITIONREGISTRY_MQH

struct SPositionRecord
{
   ulong  ticket;
   double initialRisk;    // price distance of the original stop (1R)
   double initialVolume;
   bool   partialDone;
   bool   beDone;
};

class CPositionRegistry
{
private:
   SPositionRecord m_rec[];

   int Find(const ulong ticket) const
   {
      for(int i = 0; i < ArraySize(m_rec); i++)
         if(m_rec[i].ticket == ticket) return i;
      return -1;
   }

public:
   void Register(const ulong ticket, const double initialRisk, const double initialVolume)
   {
      if(Find(ticket) >= 0) return;
      const int sz = ArraySize(m_rec);
      ArrayResize(m_rec, sz + 1);
      m_rec[sz].ticket        = ticket;
      m_rec[sz].initialRisk   = initialRisk;
      m_rec[sz].initialVolume = initialVolume;
      m_rec[sz].partialDone   = false;
      m_rec[sz].beDone        = false;
   }

   bool Get(const ulong ticket, SPositionRecord &out) const
   {
      const int i = Find(ticket);
      if(i < 0) return false;
      out = m_rec[i];
      return true;
   }

   void SetPartialDone(const ulong ticket) { const int i = Find(ticket); if(i >= 0) m_rec[i].partialDone = true; }
   void SetBeDone(const ulong ticket)      { const int i = Find(ticket); if(i >= 0) m_rec[i].beDone = true; }

   void Remove(const ulong ticket)
   {
      const int i = Find(ticket);
      if(i < 0) return;
      const int last = ArraySize(m_rec) - 1;
      m_rec[i] = m_rec[last];
      ArrayResize(m_rec, last);
   }

   //--- drop records whose position is no longer open
   void PruneClosed()
   {
      for(int i = ArraySize(m_rec) - 1; i >= 0; i--)
         if(!PositionSelectByTicket(m_rec[i].ticket))
         {
            const int last = ArraySize(m_rec) - 1;
            m_rec[i] = m_rec[last];
            ArrayResize(m_rec, last);
         }
   }

   int Count() const { return ArraySize(m_rec); }
};

#endif // INSTITUTIONALEA_POSITIONREGISTRY_MQH
