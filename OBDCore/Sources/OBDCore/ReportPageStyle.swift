import Foundation

/// The report page's style sheet. Light and dark each have their own colours, chosen
/// for contrast on their own background rather than flipped from the other.
enum ReportPageStyle {

    static let css = """
    :root{color-scheme:light dark;--page:#f3f2ee;--card:#ffffff;--ink:#1a1a1a;--dim:#595959;\
    --line:#e3e1db;--axis:#bdbdbd;--accent:#1b64be;--idle:#c4520f;--off:#a3a3a3;--earlier:#767676;\
    --caution:#7a4f00;--caution-bg:#fff0c7;--danger:#a8211a;--danger-bg:#fde3e0}
    @media (prefers-color-scheme:dark){:root{--page:#0d0d0d;--card:#1c1c1e;--ink:#f0f0f0;--dim:#a8a8a8;\
    --line:#323234;--axis:#4c4c4e;--accent:#5ea4f2;--idle:#ec8a4a;--off:#6a6a6a;--earlier:#9a9a9a;\
    --caution:#f5c25c;--caution-bg:#3a2c09;--danger:#ff8f86;--danger-bg:#401614}}
    *{box-sizing:border-box}
    html{-webkit-text-size-adjust:100%;text-size-adjust:100%}
    body{margin:0;background:var(--page);color:var(--ink);\
    font:17px/1.5 -apple-system,system-ui,sans-serif;font-variant-numeric:tabular-nums}
    main{max-width:40rem;margin:0 auto;padding:24px 16px 48px}
    h1{font-size:28px;line-height:1.2;margin:0 0 6px;overflow-wrap:anywhere}
    h2{font-size:20px;line-height:1.3;margin:0 0 12px}
    h3{font-size:17px;margin:18px 0 6px}
    p{margin:0 0 10px}
    ul{margin:0 0 10px;padding-left:22px}
    li{margin:0 0 4px}
    section{background:var(--card);border-radius:14px;padding:16px;margin:14px 0;overflow-wrap:anywhere}
    section>:last-child{margin-bottom:0}
    .dim{color:var(--dim)}
    .small{font-size:15px}
    .unit{color:var(--dim);font-weight:400}
    .est{color:var(--dim);font-weight:400;font-size:15px}
    .when{color:var(--dim);margin:0}
    .alert{margin:14px 0;padding:12px 14px;border-radius:12px;background:var(--caution-bg);\
    border-left:4px solid var(--caution)}
    .alert b{color:var(--caution)}
    .tiles{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin:14px 0}
    .tile{background:var(--card);border-radius:14px;padding:12px 14px;min-width:0}
    .tile .k{font-size:15px;color:var(--dim)}
    .tile .v{font-size:26px;font-weight:650;line-height:1.25;white-space:nowrap}
    .tile .s{font-size:15px;color:var(--dim)}
    .notes h3:first-child{margin-top:0}
    .badge{display:inline-block;font-size:14px;font-weight:650;padding:1px 9px;border-radius:999px;white-space:nowrap}
    .badge.caution{color:var(--caution);background:var(--caution-bg)}
    .badge.danger{color:var(--danger);background:var(--danger-bg)}
    .badge.normal{color:var(--dim);font-weight:500;padding-left:0;padding-right:0}
    .item{padding:12px 0;border-top:1px solid var(--line)}
    .item:first-of-type{border-top:0;padding-top:0}
    .item:last-child{padding-bottom:0}
    .head{display:flex;justify-content:space-between;align-items:baseline;gap:10px}
    .head .name{font-weight:600}
    .pair{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:4px}
    .pair .k{font-size:15px;color:var(--dim);display:block}
    .pair .v{font-weight:600}
    dl{margin:0}
    .row{display:flex;justify-content:space-between;gap:14px;padding:8px 0;border-top:1px solid var(--line)}
    .row:first-child{border-top:0;padding-top:0}
    .row dt{color:var(--dim);flex:0 0 auto;max-width:50%}
    .row dd{margin:0;text-align:right;min-width:0}
    .row.wide{display:block}
    .row.wide dd{text-align:left}
    .item dl{margin-top:6px}
    .key{display:flex;flex-wrap:wrap;gap:4px 16px;margin:0 0 12px}
    .sw{display:inline-block;width:11px;height:11px;border-radius:3px;margin-right:6px;vertical-align:-1px}
    .sw.this{background:var(--accent);border-radius:50%}
    .sw.earlier{border:2px solid var(--earlier);border-radius:50%}
    .sw.usual{width:2px;height:14px;border-radius:0;background:var(--ink);vertical-align:-2px}
    .sw.moving{background:var(--accent)}
    .sw.idle{background:var(--idle)}
    .sw.off{background:var(--off)}
    .figs{display:flex;gap:18px;flex-wrap:wrap}
    .figs .v{font-weight:600;display:block}
    .figs .k{font-size:15px;color:var(--dim)}
    svg{display:block;overflow:visible}
    svg .line{fill:none;stroke:var(--accent);stroke-width:2.25;stroke-linejoin:round;stroke-linecap:round}
    svg .grid{stroke:var(--line);stroke-width:1}
    svg .axis{stroke:var(--axis);stroke-width:1}
    svg .mark{stroke:var(--ink);stroke-width:1.25;stroke-dasharray:3 3;opacity:.55}
    svg .earlier{fill:var(--card);stroke:var(--earlier);stroke-width:2}
    svg .usual{stroke:var(--ink);stroke-width:2}
    svg .this{fill:var(--accent);stroke:var(--card);stroke-width:2}
    svg .moving,svg .fill{fill:var(--accent)}
    svg .idle{fill:var(--idle)}
    svg .off{fill:var(--off)}
    svg .track{fill:var(--line)}
    figure{margin:0}
    .trace{padding:14px 0;border-top:1px solid var(--line)}
    .trace:first-of-type{border-top:0;padding-top:0}
    .trace:last-child{padding-bottom:0}
    figcaption{margin-bottom:8px}
    figcaption .name{font-weight:600}
    .chart{display:grid;grid-template-columns:auto minmax(0,1fr);column-gap:10px}
    .chart svg{width:100%;height:120px}
    .yl{display:flex;flex-direction:column;justify-content:space-between;font-size:14px;color:var(--dim);\
    text-align:right;height:120px;line-height:1}
    .xl{grid-column:2;display:flex;justify-content:space-between;font-size:14px;color:var(--dim);margin-top:4px}
    .legend{margin:6px 0 0}
    .tick{display:inline-block;width:0;height:13px;border-left:1.5px dashed var(--ink);opacity:.6;\
    vertical-align:-2px;margin:0 4px}
    .stripbox{max-width:24rem}
    .strip{width:100%;height:auto;margin-top:6px}
    .ends{display:flex;justify-content:space-between}
    .stack{width:100%;height:20px;margin:4px 0 10px}
    .gears{display:grid;grid-template-columns:auto minmax(0,1fr) auto;gap:8px 12px;align-items:center}
    .gears .bar{width:100%;height:12px}
    .gears .g{font-weight:600}
    .gears .t{text-align:right}
    .place{font-family:ui-monospace,Menlo,monospace;font-size:16px;font-weight:600}
    table.bits{width:100%;border-collapse:collapse;font-size:14px;font-variant-numeric:tabular-nums;margin:0 0 14px}
    table.bits th{text-align:left;font-weight:500;font-size:12px;opacity:.7;padding:2px 6px 4px 0}
    table.bits td{padding:5px 6px 5px 0;border-top:1px solid var(--line);white-space:nowrap}
    table.bits td.place{font-size:14px}
    .foot{color:var(--dim);font-size:15px;text-align:center;margin-top:20px}
    @media (min-width:700px){main{padding-top:40px}.tiles{grid-template-columns:repeat(4,1fr)}}
    """
}
