//+------------------------------------------------------------------+
//|                                                  Test_Logger.mq5  |
//|   Confirms the Logger writes the Experts tab AND a CSV file.      |
//|   Writes a few sample rows, then tells you where to find them.    |
//|   No market data needed.                                          |
//+------------------------------------------------------------------+
#property script_show_inputs
#property strict

#include <InstitutionalEA/Logging/Logger.mqh>

void OnStart()
{
   Print("================ Logger test ================");

   CLogger log;
   log.Init(true, "InstitutionalEA_test_log.csv");

   log.Log("OPEN",      "EURUSD", "BUY",  0.10, 1.10000, 1.09800, 1.10400, 0.0,  "test entry");
   log.Log("MODIFY_SL", "EURUSD", "BUY",  0.10, 1.10050, 1.10000, 1.10400, 0.0,  "BE");
   log.Log("PARTIAL",   "EURUSD", "",     0.05, 0.0,     0.0,     0.0,     0.0,  "50% at 1R");
   log.Log("EXIT",      "EURUSD", "",     0.05, 1.10400, 0.0,     0.0,     20.0, "tp hit");
   log.Note("BLOCKED",  "EURUSD", "session closed");

   log.Deinit();

   Print("---------------------------------------------");
   Print("Wrote 5 rows + header to InstitutionalEA_test_log.csv");
   Print("Find it in: <data folder>/MQL5/Files/InstitutionalEA_test_log.csv");
   Print("Open it (right-click the file in MetaEditor's Navigator > Files,");
   Print("or in the terminal's File > Open Data Folder) and confirm:");
   Print("  * a header row, then 5 data rows");
   Print("  * commas separating the fields");
   Print("================ done ================");
}
