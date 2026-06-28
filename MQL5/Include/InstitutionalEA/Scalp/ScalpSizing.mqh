//+------------------------------------------------------------------+
//| ScalpSizing.mqh                                                     |
//| InstitutionalEA - Scalp lane position sizing (standalone)         |
//|                                                                    |
//| This file was referenced in the v1.6.0 handoff as an existing,     |
//| tested module ("ScalpSizing 14/14") but was confirmed missing from |
//| the repo (git log empty for this filename - never committed).     |
//| Rebuilt fresh here as a STANDALONE module, deliberately NOT routed |
//| through PositionSizing.mqh's pipeline (a design choice made        |
//| explicitly, after discussion, in favour of keeping the scalp       |
//| lane's sizing logic self-contained).                               |
//|                                                                    |
//| IMPORTANT - this file still enforces the SHARED risk budget, using  |
//| REAL MONEY (not a notional/price proxy): it expects the caller to   |
//| pass combinedRiskMoney from                                         |
//| ExposureTracker.CombinedSymbolRiskMoney(symbol, mainMagic,           |
//| scalpMagicBase) - which sums broker-accurate loss-at-stop risk        |
//| (via OrderCalcProfit, exactly as the existing SymbolRiskMoney()        |
//| already does for the main lane) across BOTH the trend/range and        |
//| scalp magic numbers. This means scalp and trend/range now measure       |
//| "risk" with the IDENTICAL formula - no separate/approximate exposure    |
//| math invented here. DO NOT remove this dependency or substitute a        |
//| simplified proxy - that was an earlier draft of this file and was        |
//| corrected once the real ExposureTracker.mqh source was available.        |
//|                                                                    |
//| Sizing modes (InpScalpSizeMode, existing input):                   |
//|   0 = fixed lot (InpScalpFixedLot, flat lot size every trade)       |
//|   1 = risk percent (InpScalpRiskPct, scaled by SL distance and      |
//|       account equity - same conceptual approach as a standard       |
//|       risk-based position sizing formula: lots = (equity *          |
//|       riskPct/100) / (slDistancePoints * pointValue))               |
//|                                                                    |
//| Final lot size = MIN(modeBasedLot, remainingRiskCapacityLot,        |
//|                       InpScalpMaxLot), then rounded down to the      |
//|                       broker's volume step and clamped to the        |
//|                       symbol's min/max volume.                       |
//|                                                                    |
//| Unit-testable: all broker/account reads (equity, tick value, point, |
//| volume step/min/max) AND the combined risk-money figure are passed  |
//| in as explicit parameters rather than read directly from             |
//| AccountInfoX()/SymbolInfoX()/ExposureTracker inside this class, so   |
//| synthetic values can drive tests without a live terminal. The       |
//| caller (ScalpManager / InstitutionalEA.mq5 OnTick) is responsible    |
//| for gathering the real values and passing them in.                   |
//+------------------------------------------------------------------+
#ifndef INSTITUTIONALEA_SCALP_SIZING_MQH
#define INSTITUTIONALEA_SCALP_SIZING_MQH

#include "ScalpTypes.mqh"

// NOTE: ENUM_SCALP_SIZE_MODE is NOT defined here - it already exists in
// Config\Inputs.mqh (SCALP_FIXED_LOT=0, SCALP_RISK_BASED=1), discovered
// via a "already used" compile error. This file uses that existing
// enum directly rather than declaring a duplicate. Inputs.mqh is
// included transitively (ScalpSizing.mqh's caller, InstitutionalEA.mq5,
// already includes Config\Inputs.mqh before this file), so no new
// #include is added here to avoid coupling this otherwise-standalone
// module to Inputs.mqh directly - if compiling this file in true
// isolation (e.g. a future unit test that doesn't go through
// InstitutionalEA.mq5's include order), add
// #include <InstitutionalEA/Config/Inputs.mqh> above this line.

//+------------------------------------------------------------------+
//| All broker/account/symbol facts needed to size a scalp trade,      |
//| gathered by the caller from live terminal calls (AccountInfoX,      |
//| SymbolInfoX) and passed in explicitly - keeps this class            |
//| unit-testable with synthetic values.                                |
//+------------------------------------------------------------------+
struct ScalpSizingMarketInfo
{
   double accountEquity;       // AccountInfoDouble(ACCOUNT_EQUITY)
   double tickValue;           // SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE)
   double tickSize;            // SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE)
   double volumeStep;          // SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP)
   double volumeMin;           // SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN)
   double volumeMax;           // SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX)
};

//+------------------------------------------------------------------+
//| Result of a sizing calculation - includes the final lot size AND   |
//| a reason/breakdown for logging, so it's clear at runtime which      |
//| term in the MIN() pipeline actually constrained the trade (useful   |
//| for diagnosing "why did scalp size to 0 / size smaller than          |
//| expected" during live operation).                                   |
//+------------------------------------------------------------------+
struct ScalpSizingResult
{
   double lots;             // final, broker-rounded lot size (0.0 if untradeable)
   double modeBasedLots;    // lot size before any caps, from fixed/risk-pct mode
   double exposureCapLots;  // max lots the remaining combined RISK-MONEY capacity allows
   string limitingFactor;   // "mode", "exposure_cap", "max_lot", or "none" (mode was smallest)
   string reason;           // human-readable summary, for logging

   void Clear()
   {
      lots            = 0.0;
      modeBasedLots   = 0.0;
      exposureCapLots = 0.0;
      limitingFactor  = "";
      reason          = "";
   }
};

//+------------------------------------------------------------------+
//| CScalpSizing                                                        |
//+------------------------------------------------------------------+
class CScalpSizing
{
private:
   ENUM_SCALP_SIZE_MODE m_sizeMode;
   double               m_fixedLot;       // InpScalpFixedLot
   double               m_riskPct;        // InpScalpRiskPct
   double               m_maxLot;         // InpScalpMaxLot
   double               m_maxSymbolRiskPct; // InpMaxSymbolRiskPct (shared cap, existing input)

   //-------------------------------------------------------------------
   // Round 'rawLots' down to the nearest valid volume step, then clamp
   // to [volumeMin, volumeMax]. Rounding DOWN (never up) is deliberate -
   // sizing should never exceed what was actually calculated as safe.
   //-------------------------------------------------------------------
   double RoundToVolumeStep(const double rawLots, const ScalpSizingMarketInfo &mkt) const
   {
      if(mkt.volumeStep <= 0.0) return 0.0;

      double steps = MathFloor(rawLots / mkt.volumeStep);
      double rounded = steps * mkt.volumeStep;

      if(rounded < mkt.volumeMin) return 0.0; // below broker minimum - cannot trade at all
      if(rounded > mkt.volumeMax) return mkt.volumeMax;
      return rounded;
   }

public:
   void Init(const ENUM_SCALP_SIZE_MODE sizeMode, const double fixedLot,
             const double riskPct, const double maxLot, const double maxSymbolRiskPct)
   {
      m_sizeMode         = sizeMode;
      m_fixedLot         = fixedLot;
      m_riskPct          = riskPct;
      m_maxLot           = maxLot;
      m_maxSymbolRiskPct = maxSymbolRiskPct;
   }

   //-------------------------------------------------------------------
   // CalculateLotSize
   //   entryPrice, stopLossPrice : from ScalpEntryRequest (S3/S4 output)
   //   mkt                       : broker/account facts, caller-gathered
   //   combinedRiskMoney         : current TOTAL broker-accurate
   //                               loss-at-stop risk money across BOTH
   //                               lanes, from
   //                               ExposureTracker.CombinedSymbolRiskMoney()
   //                               - caller fetches this fresh each
   //                               call, so it reflects whatever
   //                               trend/range already committed THIS
   //                               tick. Same money unit, same
   //                               OrderCalcProfit-based formula the
   //                               main lane already uses - no proxy.
   //   maxAllowedRiskMoney       : InpMaxSymbolRiskPct expressed in
   //                               money (equity * pct/100), i.e. the
   //                               absolute ceiling. Caller computes
   //                               this once per tick (equity is already
   //                               available to the caller) and passes
   //                               it in.
   //-------------------------------------------------------------------
   ScalpSizingResult CalculateLotSize(const double entryPrice, const double stopLossPrice,
                                       const ScalpSizingMarketInfo &mkt,
                                       const double combinedRiskMoney,
                                       const double maxAllowedRiskMoney)
   {
      ScalpSizingResult result;
      result.Clear();

      double slDistance = MathAbs(entryPrice - stopLossPrice);
      if(slDistance <= 0.0 || mkt.tickSize <= 0.0)
      {
         result.reason = "invalid SL distance or tick size - cannot size";
         return result;
      }

      double ticksInSL  = slDistance / mkt.tickSize;
      double riskPerLot = ticksInSL * mkt.tickValue; // money risked per 1.0 lot at this SL distance

      if(riskPerLot <= 0.0)
      {
         result.reason = "invalid tick value/size - cannot compute risk-based lots";
         return result;
      }

      //--- Step 1: mode-based lot size, before any caps ------------------
      double modeBasedLots = 0.0;
      if(m_sizeMode == SCALP_FIXED_LOT)
      {
         modeBasedLots = m_fixedLot;
      }
      else // SCALP_RISK_BASED
      {
         double riskAmount = mkt.accountEquity * (m_riskPct / 100.0);
         modeBasedLots = riskAmount / riskPerLot;
      }
      result.modeBasedLots = modeBasedLots;

      //--- Step 2: remaining combined risk-money capacity, in lots --------
      // This is what makes first-come-first-served real: if trend/range
      // already consumed risk-money this tick, remainingRiskMoney
      // shrinks, and so does the lot size this lane is allowed to take.
      // Same money unit, same per-position formula (OrderCalcProfit) as
      // the main lane's own ExposureTracker calls - no separate/
      // approximate notional conversion.
      double remainingRiskMoney = MathMax(0.0, maxAllowedRiskMoney - combinedRiskMoney);
      double exposureCapLots    = remainingRiskMoney / riskPerLot;
      result.exposureCapLots    = exposureCapLots;

      //--- Step 3: MIN() pipeline -----------------------------------------
      double finalLots = modeBasedLots;
      result.limitingFactor = "mode";

      if(exposureCapLots < finalLots)
      {
         finalLots = exposureCapLots;
         result.limitingFactor = "exposure_cap";
      }

      if(m_maxLot < finalLots)
      {
         finalLots = m_maxLot;
         result.limitingFactor = "max_lot";
      }

      //--- Step 4: broker rounding/clamping --------------------------------
      double rounded = RoundToVolumeStep(finalLots, mkt);

      result.lots = rounded;
      result.reason = StringFormat(
         "mode=%.4f exposure_cap=%.4f max_lot=%.4f -> pre-round=%.4f -> final=%.4f (limited by %s)",
         result.modeBasedLots, result.exposureCapLots, m_maxLot, finalLots, rounded,
         result.limitingFactor);

      return result;
   }
};

#endif // INSTITUTIONALEA_SCALP_SIZING_MQH

