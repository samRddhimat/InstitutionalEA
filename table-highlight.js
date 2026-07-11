/* table-highlight.js
   MT5 Strategy Tester Report - click a cell in a Deals row to highlight it
   plus that row's Profit cell, coloured by the sign of the profit.
   Clicking the same cell again toggles the highlight off.

   NOTE: the report has NO table ids, and Orders + Deals live inside the SAME
   <table>. Deals rows have 13 <td>s; Orders rows have 11 (Volume and Time use
   colspan="2"). We use that cell count to tell the two sections apart.

   Deals columns:
     0 Time | 1 Deal | 2 Symbol | 3 Type | 4 Direction | 5 Volume | 6 Price
     7 Order | 8 Commission | 9 Swap | 10 PROFIT | 11 Balance | 12 Comment
*/
(function () {
  'use strict';

  var PROFIT_COL  = 10;   // Profit column, Deals rows
  var DEALS_CELLS = 13;   // a row with exactly 13 cells is a Deals row
  var ALL = ['clicked-cell', 'val-negative', 'val-zero', 'val-positive'];

  function valueClass(text) {
    // "9 999.89" / "1 234,00" -> strip spaces and non-breaking spaces first
    var n = parseFloat(String(text).replace(/[\s\u00A0]/g, ''));
    if (isNaN(n)) return null;
    if (n < 0)    return 'val-negative';
    if (n === 0)  return 'val-zero';
    return 'val-positive';
  }

  function clearAll() {
    var i, j, els = document.querySelectorAll('.' + ALL.join(', .'));
    for (i = 0; i < els.length; i++) {
      for (j = 0; j < ALL.length; j++) {
        els[i].classList.remove(ALL[j]);
      }
    }
  }

  function onClick(e) {
    var cell = e.target.closest ? e.target.closest('td') : null;
    if (!cell) return;

    var row = cell.parentElement;
	
    if (!row || row.cells.length !== DEALS_CELLS) return;  // not a Deals row
	console.log(row);
    var wasClicked = cell.classList.contains('clicked-cell');

    clearAll();
    if (wasClicked) return;                                // toggle off
	console.log(wasClicked);
    cell.classList.add('clicked-cell');

    var profit = row.cells[PROFIT_COL];
	console.log('profit ' + profit);
    if (profit) {
      var cls = valueClass(profit.textContent);
	  console.log('cls ' + cls);
      if (cls) profit.classList.add(cls);
    }
  }

  function init() {
    document.addEventListener('click', onClick);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();   // script loaded after the DOM was already parsed
  }
})();
