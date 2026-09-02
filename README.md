# ScalperGuardEA

**ScalperGuardEA** est un Expert Advisor pour MetaTrader 5 écrit en MQL5. Il propose une base de scalping automatisé fondée sur le croisement de deux moyennes mobiles exponentielles, un filtre RSI, une volatilité minimale mesurée par ATR, un filtre de spread et une fenêtre horaire.

> **Avertissement financier.** Je suis une IA et non un conseiller financier agréé. Ce code est un outil technique et non une garantie de rendement. Le scalping comporte des risques élevés : spread, commissions, glissement, latence, erreurs de cotation et pertes rapides. Testez-le d’abord dans le Strategy Tester puis sur compte démo.

## Logique de fonctionnement

Sur une nouvelle bougie du timeframe choisi, l’EA examine les bougies clôturées. Un achat est envisagé lorsque l’EMA rapide croise l’EMA lente à la hausse et que le RSI se trouve dans la zone d’achat configurée. Une vente est envisagée lorsque le croisement est baissier et que le RSI se trouve dans la zone de vente. L’ATR sert à calculer le stop-loss et le take-profit ainsi qu’à éviter les périodes de volatilité trop faible.

Le volume est calculé à partir du pourcentage de risque renseigné et de la distance entre le prix d’entrée et le stop-loss. L’EA limite le nombre de positions correspondant à son symbole et à son identifiant magique. Il peut déplacer le stop au break-even puis appliquer un trailing stop basé sur l’ATR.

| Paramètre | Valeur initiale | Rôle |
|---|---:|---|
| `InpTimeframe` | M5 | Unité de temps des signaux |
| `InpFastEMA` / `InpSlowEMA` | 9 / 21 | Détection de tendance et de croisement |
| `InpRSIPeriod` | 14 | Période du RSI |
| `InpRiskPercent` | 0,50 % | Risque théorique maximal par position, selon les spécifications du symbole |
| `InpSL_ATR_Mult` | 1,50 | Distance du stop en multiples d’ATR |
| `InpTP_ATR_Mult` | 2,00 | Distance de l’objectif en multiples d’ATR |
| `InpMaxSpreadPoints` | 25 | Spread maximal autorisé en points |
| `InpStartHour` / `InpEndHour` | 7 / 20 | Heures de prise de nouveaux signaux, selon l’heure serveur |
| `InpMaxPositions` | 1 | Nombre maximal de positions de cet EA sur le symbole |

## Installation

Copiez `ScalperGuardEA.mq5` dans le dossier `MQL5/Experts` de votre terminal MetaTrader 5. Ouvrez ensuite le fichier dans MetaEditor, compilez-le, puis attachez l’EA à un graphique. Activez l’algo-trading uniquement après avoir vérifié les paramètres et les résultats du test.

Pour tester, ouvrez le Strategy Tester, sélectionnez l’EA, le symbole et le timeframe, choisissez une période historique suffisamment longue et utilisez de préférence un mode de simulation avec ticks réels lorsque vos données le permettent. Comparez plusieurs périodes et ne calibrez pas les paramètres uniquement sur une période passée : un résultat historique peut ne pas se reproduire.

## Limites importantes

Cette version ne contient pas de filtre de nouvelles économiques, de limite de perte journalière, de validation multi-symboles ni de connexion à un service externe. Elle ne promet donc ni rentabilité ni protection contre tous les scénarios de marché. Le risque réel dépend aussi du broker, de la taille minimale de lot, du tick value, de la commission, du spread et du glissement.

Avant toute utilisation réelle, vérifiez le code dans MetaEditor, contrôlez les retcodes d’exécution dans le journal, réalisez un backtest hors échantillon, puis effectuez une période de forward-test en démo. N’augmentez pas le risque pour compenser une série de pertes.
