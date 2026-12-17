// Checks the Box Office Mojo parsers in apps-script/BoxOffice.gs against both page layouts
// (before and after BOM's December 2026 redesign). Run:  node tests/bom_parse_test.js
// Optional: pass saved BOM pages to also print what they parse to, e.g.
//   node tests/bom_parse_test.js title=/path/title.html release=/path/release.html
const fs = require("fs"), vm = require("vm"), path = require("path"), assert = require("assert");

const ctx = {};
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, "../apps-script/BoxOffice.gs"), "utf8"), ctx);
const { extractDomesticBO, extractOpeningWeekend, parseReleasePageTable } = ctx;

// Trimmed copies of the parts of the real pages the parsers read.
const TITLE_NEW = `
<div class="mojo-tab-container"><a>Domestic</a><a>International</a><a>Worldwide</a></div>
<div class="mojo-hero-total"><span class="mojo-hero-total-label">Worldwide</span>
  <span class="money mojo-hero-total-value">$1,012,633,975</span></div>
<div class="mojo-hero-total"><span class="mojo-hero-total-label">
  <span class="mojo-hero-totals-swatch mojo-hero-total-domestic" aria-hidden="true"></span>
  Domestic (<span class="percent">42.4%</span>)</span>
  <span class="money mojo-hero-total-value">$429,814,610</span></div>
<div class="mojo-hero-total"><span class="mojo-hero-total-label">
  International (<span class="percent">57.6%</span>)</span>
  <span class="money mojo-hero-total-value">$582,819,365</span></div>
<div><span class="a-size-small mojo-area-banner-label">Opening Weekend <span class="mojo-area-banner-qualifier">(domestic)</span></span><br/>
  <span class="mojo-area-banner-value a-text-bold"><span class="money">$131,703,340</span></span></div>
<table><tr><th><a href="?sort=opening">Opening Weekend</a></th></tr><tr><td><span class="money">$9,999,999</span></td></tr></table>`;

const TITLE_OLD = `
<div class="mojo-tab-container"><a>Domestic</a><a>International</a><a>Worldwide</a></div>
<div class="a-section"><span>Domestic (<span class="percent">42.4%</span>)</span><br/>
  <span class="a-size-medium a-text-bold"><span class="money">$429,814,610</span></span></div>
<div class="a-section"><span>International (<span class="percent">57.6%</span>)</span><br/>
  <span class="money">$582,819,365</span></div>
<div class="a-section"><span>Worldwide</span><br/><span class="money">$1,012,633,975</span></div>
<div class="a-section"><span>Domestic Opening</span><span class="money">$131,703,340</span></div>`;

// A page with only the worldwide figure (no domestic release): must not guess.
const TITLE_NO_DOMESTIC = `
<div class="mojo-tab-container"><a>Domestic</a><a>Worldwide</a></div>
<div class="mojo-hero-total"><span class="mojo-hero-total-label">Worldwide</span>
  <span class="money mojo-hero-total-value">$12,345,678</span></div>`;

const RELEASE_NEW = `<table>
<tr><th>Date</th><th>Rank</th><th>Daily</th><th>%± YD</th><th>%± LW</th><th>Theaters</th><th>Avg</th><th>To Date</th><th>Day #</th></tr>
<tr><td><a>Wed Dec 30</a></td><td>1</td><td><span class="money">$5,000,000</span></td><td>-</td><td>-</td><td>4,000</td><td>$1,250</td><td><span class="money">$5,000,000</span></td><td>1</td></tr>
<tr><td><a>Thu Dec 31</a></td><td>1</td><td><span class="money">$4,000,000</span></td><td>-20%</td><td>-</td><td>4,000</td><td>$1,000</td><td><span class="money">$9,000,000</span></td><td>2</td></tr>
<tr><td><a>Fri Jan 1</a>New Year's Day</td><td>1</td><td><span class="money">$6,000,000</span></td><td>+50%</td><td>-</td><td>4,000</td><td>$1,500</td><td><span class="money">$15,000,000</span></td><td>3</td></tr>
</table>`;

const RELEASE_OLD = `<table>
<tr><th>Date</th><th>DOW</th><th>Rank</th><th>Daily</th><th>%± YD</th><th>%± LW</th><th>Theaters</th><th>Avg</th><th>To Date</th><th>Day</th><th>Estimated</th></tr>
<tr><td>Nov 20</td><td>Friday</td><td>1</td><td>$55,642,039</td><td>-</td><td>-</td><td>4,018</td><td>$13,848</td><td>$55,642,039</td><td>1</td><td>false</td></tr>
<tr><td>Nov 21</td><td>Saturday</td><td>1</td><td>$36,167,049</td><td>-35%</td><td>-</td><td>4,018</td><td>$9,001</td><td>$91,809,088</td><td>2</td><td>false</td></tr>
</table>`;

let n = 0;
function check(name, fn) { fn(); n++; console.log("ok  " + name); }

check("new layout: domestic, not worldwide", () => assert.strictEqual(extractDomesticBO(TITLE_NEW), 429814610));
check("old layout: domestic", () => assert.strictEqual(extractDomesticBO(TITLE_OLD), 429814610));
check("no domestic figure: null, never the worldwide total", () => assert.strictEqual(extractDomesticBO(TITLE_NO_DOMESTIC), null));
check("new layout: opening weekend from the domestic banner, not the table", () => assert.strictEqual(extractOpeningWeekend(TITLE_NEW), 131703340));
check("old layout: opening weekend", () => assert.strictEqual(extractOpeningWeekend(TITLE_OLD), 131703340));
check("no opening label: 0", () => assert.strictEqual(extractOpeningWeekend(TITLE_NO_DOMESTIC), 0));
check("new release table: weekday dates, columns by heading, year rolls over", () => {
  const rows = JSON.parse(JSON.stringify(parseReleasePageTable(RELEASE_NEW, "2026")));
  assert.deepStrictEqual(rows, [
    { date: "2026-12-30", daily: 5000000, cumulative: 5000000 },
    { date: "2026-12-31", daily: 4000000, cumulative: 9000000 },
    { date: "2027-01-01", daily: 6000000, cumulative: 15000000 }]);
});
check("old release table", () => {
  const rows = JSON.parse(JSON.stringify(parseReleasePageTable(RELEASE_OLD, "2026")));
  assert.deepStrictEqual(rows, [
    { date: "2026-11-20", daily: 55642039, cumulative: 55642039 },
    { date: "2026-11-21", daily: 36167049, cumulative: 91809088 }]);
});

for (const arg of process.argv.slice(2)) {
  const [kind, file] = arg.split("=");
  const html = fs.readFileSync(file, "utf8");
  if (kind === "title") console.log(file, "domestic", extractDomesticBO(html), "opening", extractOpeningWeekend(html));
  if (kind === "release") { const r = parseReleasePageTable(html, "2026"); console.log(file, r.length, "days", r[0], r[r.length - 1]); }
}
console.log(n + " checks passed");
