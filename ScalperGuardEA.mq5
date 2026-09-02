//+------------------------------------------------------------------+
//|                                              ScalperGuardEA.mq5  |
//|  Scalping multi-filtres : EMA + RSI + ATR, gestion du risque      |
//|  A utiliser d'abord en Strategy Tester et sur compte démo.        |
//+------------------------------------------------------------------+
#property strict
#property version   "1.00"
#property description "EA de scalping pedagogique avec filtres EMA/RSI/ATR et gestion du risque."

#include <Trade/Trade.mqh>

CTrade trade;

input group "Signal"
input ENUM_TIMEFRAMES InpTimeframe       = PERIOD_M5;
input int             InpFastEMA         = 9;
input int             InpSlowEMA         = 21;
input int             InpRSIPeriod       = 14;
input double          InpBuyRSIMin       = 52.0;
input double          InpBuyRSIMax       = 72.0;
input double          InpSellRSIMin      = 28.0;
input double          InpSellRSIMax      = 48.0;
input int             InpATRPeriod       = 14;
input double          InpMinATRPoints    = 20.0;

input group "Risque et sorties"
input double          InpRiskPercent     = 0.50;
input double          InpSL_ATR_Mult     = 1.50;
input double          InpTP_ATR_Mult     = 2.00;
input double          InpBreakEvenRR     = 1.00;
input double          InpBreakEvenOffset = 2.0;
input double          InpTrailingATRMult = 1.00;
input int             InpMaxPositions    = 1;
input long            InpMagic           = 26090201;

input group "Filtres d'execution"
input double          InpMaxSpreadPoints = 25.0;
input int             InpStartHour       = 7;
input int             InpEndHour         = 20;
input int             InpDeviationPoints = 10;
input bool            InpAllowBuy        = true;
input bool            InpAllowSell       = true;

int hFastEMA = INVALID_HANDLE;
int hSlowEMA = INVALID_HANDLE;
int hRSI     = INVALID_HANDLE;
int hATR     = INVALID_HANDLE;
datetime lastBarTime = 0;

bool IsNewBar()
{
   datetime t[1];
   if(CopyTime(_Symbol, InpTimeframe, 0, 1, t) != 1)
      return false;
   if(t[0] == lastBarTime)
      return false;
   lastBarTime = t[0];
   return true;
}

bool ReadBuffer(const int handle, const int shift, double &value)
{
   double data[1];
   if(CopyBuffer(handle, 0, shift, 1, data) != 1)
      return false;
   value = data[0];
   return true;
}

int VolumeDigits()
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   int digits = 0;
   while(step < 1.0 && digits < 8)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

double NormalizeVolume(double volume)
{
   double minVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0)
      return 0.0;
   volume = MathMax(minVol, MathMin(maxVol, volume));
   volume = MathFloor(volume / step) * step;
   return NormalizeDouble(volume, VolumeDigits());
}

double CalculateVolume(const double entry, const double stop)
{
   double riskMoney = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPercent / 100.0;
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double distance  = MathAbs(entry - stop);
   if(riskMoney <= 0.0 || tickSize <= 0.0 || tickValue <= 0.0 || distance <= 0.0)
      return 0.0;
   double lossPerLot = distance / tickSize * tickValue;
   if(lossPerLot <= 0.0)
      return 0.0;
   return NormalizeVolume(riskMoney / lossPerLot);
}

bool IsTradingWindow()
{
   MqlDateTime now;
   TimeToStruct(TimeTradeServer(), now);
   if(InpStartHour == InpEndHour)
      return true;
   if(InpStartHour < InpEndHour)
      return (now.hour >= InpStartHour && now.hour < InpEndHour);
   return (now.hour >= InpStartHour || now.hour < InpEndHour);
}

bool SpreadIsAcceptable()
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return false;
   double spreadPoints = (tick.ask - tick.bid) / _Point;
   return (spreadPoints <= InpMaxSpreadPoints);
}

int CountOurPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (long)PositionGetInteger(POSITION_MAGIC) == InpMagic)
         count++;
   }
   return count;
}

void ManagePositions()
{
   double atr;
   if(!ReadBuffer(hATR, 0, atr) || atr <= 0.0)
      return;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   int stopsLevel = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minStopDistance = MathMax((double)stopsLevel * _Point, 2.0 * _Point);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (long)PositionGetInteger(POSITION_MAGIC) != InpMagic)
         continue;

      long type      = PositionGetInteger(POSITION_TYPE);
      double open    = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl      = PositionGetDouble(POSITION_SL);
      double tp      = PositionGetDouble(POSITION_TP);
      double current = (type == POSITION_TYPE_BUY ? tick.bid : tick.ask);
      double initialRisk = (tp > 0.0 ? MathAbs(tp - open) * InpSL_ATR_Mult / InpTP_ATR_Mult : atr * InpSL_ATR_Mult);
      if(initialRisk <= 0.0)
         continue;

      double profitDistance = (type == POSITION_TYPE_BUY ? current - open : open - current);
      double newSL = sl;
      if(profitDistance >= initialRisk * InpBreakEvenRR)
      {
         double be = (type == POSITION_TYPE_BUY ? open + InpBreakEvenOffset * _Point : open - InpBreakEvenOffset * _Point);
         if(type == POSITION_TYPE_BUY && (sl == 0.0 || be > sl)) newSL = be;
         if(type == POSITION_TYPE_SELL && (sl == 0.0 || be < sl)) newSL = be;
      }

      double trail = atr * InpTrailingATRMult;
      if(type == POSITION_TYPE_BUY)
      {
         double candidate = current - trail;
         if(candidate > newSL && candidate < current - minStopDistance)
            newSL = candidate;
      }
      else
      {
         double candidate = current + trail;
         if((newSL == 0.0 || candidate < newSL) && candidate > current + minStopDistance)
            newSL = candidate;
      }

      newSL = NormalizeDouble(newSL, _Digits);
      if(newSL > 0.0 && MathAbs(newSL - sl) >= _Point)
         trade.PositionModify(ticket, newSL, tp);
   }
}

bool OpenTrade(const bool isBuy, const double atr)
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return false;
   int stopsLevel = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minStopDistance = MathMax((double)stopsLevel * _Point, 2.0 * _Point);
   double entry = (isBuy ? tick.ask : tick.bid);
   double slDistance = MathMax(atr * InpSL_ATR_Mult, minStopDistance);
   double tpDistance = MathMax(atr * InpTP_ATR_Mult, minStopDistance);
   double sl = (isBuy ? entry - slDistance : entry + slDistance);
   double tp = (isBuy ? entry + tpDistance : entry - tpDistance);
   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);
   double volume = CalculateVolume(entry, sl);
   if(volume <= 0.0)
   {
      Print("Volume invalide ou risque trop faible pour ce symbole.");
      return false;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   bool ok = (isBuy ? trade.Buy(volume, _Symbol, entry, sl, tp, "ScalperGuard BUY")
                    : trade.Sell(volume, _Symbol, entry, sl, tp, "ScalperGuard SELL"));
   if(!ok)
      PrintFormat("Echec ordre %s: %s", (isBuy ? "BUY" : "SELL"), trade.ResultRetcodeDescription());
   return ok;
}

void EvaluateSignals()
{
   if(!IsTradingWindow() || !SpreadIsAcceptable() || CountOurPositions() >= InpMaxPositions)
      return;

   double fast1, fast2, slow1, slow2, rsi1, atr1;
   if(!ReadBuffer(hFastEMA, 1, fast1) || !ReadBuffer(hFastEMA, 2, fast2) ||
      !ReadBuffer(hSlowEMA, 1, slow1) || !ReadBuffer(hSlowEMA, 2, slow2) ||
      !ReadBuffer(hRSI, 1, rsi1) || !ReadBuffer(hATR, 1, atr1))
      return;
   if(atr1 / _Point < InpMinATRPoints)
      return;

   bool crossUp = (fast2 <= slow2 && fast1 > slow1);
   bool crossDn = (fast2 >= slow2 && fast1 < slow1);
   bool buySignal  = InpAllowBuy  && crossUp && rsi1 >= InpBuyRSIMin && rsi1 <= InpBuyRSIMax;
   bool sellSignal = InpAllowSell && crossDn && rsi1 >= InpSellRSIMin && rsi1 <= InpSellRSIMax;

   if(buySignal)  OpenTrade(true, atr1);
   if(sellSignal) OpenTrade(false, atr1);
}

int OnInit()
{
   if(InpFastEMA <= 0 || InpSlowEMA <= InpFastEMA || InpRiskPercent <= 0.0 ||
      InpSL_ATR_Mult <= 0.0 || InpTP_ATR_Mult <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   hFastEMA = iMA(_Symbol, InpTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   hSlowEMA = iMA(_Symbol, InpTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   hRSI     = iRSI(_Symbol, InpTimeframe, InpRSIPeriod, PRICE_CLOSE);
   hATR     = iATR(_Symbol, InpTimeframe, InpATRPeriod);
   if(hFastEMA == INVALID_HANDLE || hSlowEMA == INVALID_HANDLE || hRSI == INVALID_HANDLE || hATR == INVALID_HANDLE)
      return INIT_FAILED;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   Print("ScalperGuardEA initialise. Tester/demo recommande avant tout compte reel.");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hFastEMA != INVALID_HANDLE) IndicatorRelease(hFastEMA);
   if(hSlowEMA != INVALID_HANDLE) IndicatorRelease(hSlowEMA);
   if(hRSI     != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hATR     != INVALID_HANDLE) IndicatorRelease(hATR);
}

void OnTick()
{
   ManagePositions();
   if(IsNewBar())
      EvaluateSignals();
}
//+------------------------------------------------------------------+
