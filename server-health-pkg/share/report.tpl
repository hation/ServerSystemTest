<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>
{{TITLE}}
</title>
<style>
:root {
  --pass: #1b7f3b;
  --warn: #a86900;
  --fail: #b3261e;
  --info: #1a5fb4;
  --skip: #5f6368;
  --ink: #1f2328;
  --line: #d8dde3;
  --bg: #f4f6f8;
}
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; }
body {
  background: var(--bg);
  color: var(--ink);
  font-family: "Microsoft YaHei", "Noto Sans CJK SC", "Source Han Sans SC", "WenQuanYi Micro Hei", sans-serif;
  font-size: 14px;
  line-height: 1.6;
  padding-bottom: 48px;
}
header {
  background: #12395c;
  color: #fff;
  padding: 22px 28px 18px;
}
header h1 { margin: 0 0 10px; font-size: 20px; font-weight: 600; letter-spacing: .5px; }
.meta { display: flex; flex-wrap: wrap; gap: 6px 22px; font-size: 13px; opacity: .94; }
.meta b { font-weight: 600; }
.v-PASS { color: #8bf0a8; }
.v-WARN { color: #ffd479; }
.v-FAIL { color: #ff9a90; }
main { max-width: 1440px; margin: 0 auto; padding: 0 20px; }
.kpi-row { display: flex; flex-wrap: wrap; gap: 12px; margin: 20px 0 8px; }
.kpi {
  flex: 1 1 140px;
  background: #fff;
  border: 1px solid var(--line);
  border-radius: 8px;
  padding: 12px 14px;
  text-align: center;
}
.kpi .num { font-size: 26px; font-weight: 700; line-height: 1.2; }
.kpi .lbl { font-size: 12px; color: #5b6470; margin-top: 2px; }
.k-pass .num { color: var(--pass); }
.k-warn .num { color: var(--warn); }
.k-fail .num { color: var(--fail); }
.k-info .num { color: var(--info); }
.k-skip .num { color: var(--skip); }
.k-verdict { background: #fbfcfd; border-color: #b9c3cd; }
.k-verdict .num { font-size: 22px; }
.k-verdict .num.v-PASS { color: var(--pass); }
.k-verdict .num.v-WARN { color: var(--warn); }
.k-verdict .num.v-FAIL { color: var(--fail); }
.filters { margin: 8px 0 12px; display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.filters .tip { font-size: 12px; color: #5b6470; }
.filter-btn {
  border: 1px solid var(--line);
  background: #fff;
  color: var(--ink);
  border-radius: 14px;
  padding: 4px 14px;
  font-size: 13px;
  cursor: pointer;
}
.filter-btn.active { background: #12395c; border-color: #12395c; color: #fff; }
.table-wrap { background: #fff; border: 1px solid var(--line); border-radius: 8px; overflow-x: auto; }
table { border-collapse: collapse; width: 100%; font-size: 13px; }
th, td { border-bottom: 1px solid #eceff2; padding: 8px 10px; text-align: left; vertical-align: top; }
th { background: #eef1f5; font-weight: 600; white-space: nowrap; position: sticky; top: 0; }
tbody tr:hover { background: #f7f9fb; }
.mono { font-family: Consolas, "Courier New", monospace; font-size: 12px; }
.path { word-break: break-all; }
.badge {
  display: inline-block;
  padding: 1px 8px;
  border-radius: 10px;
  font-size: 12px;
  font-weight: 600;
  color: #fff;
}
.b-FAIL { background: var(--fail); }
.b-WARN { background: var(--warn); }
.b-PASS { background: var(--pass); }
.b-INFO { background: var(--info); }
.b-SKIP { background: var(--skip); }
tr.st-FAIL td:first-child { box-shadow: inset 3px 0 0 var(--fail); }
tr.st-WARN td:first-child { box-shadow: inset 3px 0 0 var(--warn); }
tr.st-PASS td:first-child { box-shadow: inset 3px 0 0 var(--pass); }
tr.st-INFO td:first-child { box-shadow: inset 3px 0 0 var(--info); }
tr.st-SKIP td:first-child { box-shadow: inset 3px 0 0 var(--skip); }
tr.empty td { text-align: center; color: #5b6470; padding: 22px 10px; }
footer {
  max-width: 1440px;
  margin: 22px auto 0;
  padding: 0 20px;
  color: #4b5560;
  font-size: 12px;
}
footer p { margin: 4px 0; }
footer code { background: #eef1f5; border-radius: 4px; padding: 0 4px; }
footer .dim { color: #7b848f; word-break: break-all; }
@media print {
  body { background: #fff; }
  .filters { display: none; }
  .table-wrap { border: 1px solid #ccc; }
}
</style>
</head>
<body>
<header>
<h1>
{{TITLE}}
</h1>
{{META}}
</header>
<main>
<section class="kpi-row">
{{KPI}}
</section>
<section class="filters">
<button class="filter-btn active" type="button" data-status="ALL">全部</button>
<button class="filter-btn" type="button" data-status="FAIL">只看 FAIL</button>
<button class="filter-btn" type="button" data-status="WARN">只看 WARN</button>
<button class="filter-btn" type="button" data-status="PASS">只看 PASS</button>
<button class="filter-btn" type="button" data-status="INFO">只看 INFO</button>
<button class="filter-btn" type="button" data-status="SKIP">只看 SKIP</button>
<span class="tip">点按钮按状态筛选表格行</span>
</section>
<section class="table-wrap">
{{FINDINGS}}
</section>
</main>
<footer>
{{FOOTER}}
</footer>
<script>
(function () {
  var btns = document.querySelectorAll('.filter-btn');
  var rows = document.querySelectorAll('#findings tbody tr');
  function apply(sel) {
    for (var i = 0; i < rows.length; i++) {
      var st = rows[i].getAttribute('data-status');
      rows[i].style.display = (sel === 'ALL' || st === sel) ? '' : 'none';
    }
  }
  for (var j = 0; j < btns.length; j++) {
    btns[j].addEventListener('click', function () {
      for (var k = 0; k < btns.length; k++) {
        btns[k].className = 'filter-btn';
      }
      this.className = 'filter-btn active';
      apply(this.getAttribute('data-status'));
    });
  }
})();
</script>
</body>
</html>
