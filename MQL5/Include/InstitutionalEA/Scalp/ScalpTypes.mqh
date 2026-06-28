//+------------------------------------------------------------------+
//| ScalpTypes.mqh                                                     |
//| InstitutionalEA - shared scalp-lane types                         |
//|                                                                    |
//| NOTE ON SCOPE (v1.7.0 rebuild):                                    |
//| This file was found to be missing from the repo entirely (git log  |
//| confirms it was never committed) despite being referenced as an    |
//| existing foundations file. It is being rebuilt here DELIBERATELY   |
//| SMALL: generic trade-context/action vocabulary (entry, SL, R-      |
//| multiple, never-loosen ratchet helpers) already exists in the      |
//| project's TradeManagement\TradeTypes.mqh (STradeContext,            |
//| STradeAction, ProfitR(), TighterSL(), IsImprovement(),              |
//| IsValidStop()) and is REUSED here rather than duplicated. This file |
//| therefore only holds what is genuinely scalp-specific: the session |
//| and signal-direction enums used by ScalpBreakoutSignal/ScalpManager.|
//|                                                                    |
//| ScalpSizing.mqh (also missing, also never committed per git log)   |
//| is NOT rebuilt in this drop - it is out of scope for the S2/S3/S4   |
//| work requested. Flagging this explicitly so it isn't assumed to    |
//| exist: PositionSizing.mqh / the OnTick patch still need a working  |
//| scalp sizing path, and right now there isn't one. See              |
//| PATCH_InstitutionalEA.mq5.txt and the CHANGELOG for this gap.       |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SCALP_TYPES_MQH
#define INSTITUTIONALEA_SCALP_TYPES_MQH

#include <InstitutionalEA/TradeManagement/TradeTypes.mqh>

//+------------------------------------------------------------------+
//| Which session-open window produced a given range/signal.          |
//+------------------------------------------------------------------+
enum ENUM_SCALP_SESSION
{
   SCALP_SESSION_NONE    = 0,
   SCALP_SESSION_LONDON  = 1,
   SCALP_SESSION_NEWYORK = 2
};

//+------------------------------------------------------------------+
//| Breakout direction signal. Deliberately NOT reusing TradeTypes'    |
//| bare int (+1/-1) here because "no signal" needs a distinct third   |
//| state (0 is already meaningful as "short" if we reused that        |
//| convention loosely) - this enum keeps NONE explicit and            |
//| unambiguous at every call site.                                    |
//+------------------------------------------------------------------+
enum ENUM_SCALP_SIGNAL
{
   SCALP_SIGNAL_NONE  = 0,
   SCALP_SIGNAL_LONG  = 1,
   SCALP_SIGNAL_SHORT = -1
};

//+------------------------------------------------------------------+
//| Convert a scalp signal direction to TradeTypes' +1/-1 'type'       |
//| convention, for constructing an STradeContext/STradeAction.        |
//| Returns 0 if signal is NONE (caller should never act on a 0).      |
//+------------------------------------------------------------------+
int ScalpSignalToType(const ENUM_SCALP_SIGNAL sig)
{
   if(sig == SCALP_SIGNAL_LONG)  return 1;
   if(sig == SCALP_SIGNAL_SHORT) return -1;
   return 0;
}

#endif // INSTITUTIONALEA_SCALP_TYPES_MQH
