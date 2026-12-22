# -*- coding: utf-8 -*-
"""Refactor SiteService to use DomainResolver."""
import io

p = r"E:\workspace\mrds\MrdsApp\entry\src\main\ets\service\SiteService.ets"
s = io.open(p, encoding="utf-8").read()

s = s.replace(
    "import { util } from '@kit.ArkTS';\nimport { HttpClient } from '../net/HttpClient';",
    "import { HttpClient } from '../net/HttpClient';\nimport { DomainResolver } from './DomainResolver';")

start = s.find("  /**\n   * 站点内容域名为")
end = s.find("  static base(): string {")
assert start > 0 and end > start, "anchor not found"
replacement = """  /** 兼容旧调用：强制刷新 3 条线路 */
  static async fetchRouteLines(): Promise<string[]> {
    return DomainResolver.routes(true);
  }

"""
s = s[:start] + replacement + s[end:]

s = s.replace("""    const routes: string[] = await SiteService.ensureRoutes();
    for (let i = 0; i < routes.length; i++) {
      seeds.push(routes[i]);
    }""",
"""    const routes: string[] = await DomainResolver.routes();
    for (let i = 0; i < routes.length; i++) {
      seeds.push(routes[i]);
    }""")

s = s.replace("    const generated: string[] = SiteService.generatedSeeds();",
              "    const generated: string[] = DomainResolver.generatedSeeds();")

s = s.replace("""        if (origin.length > 0 && origin !== SiteService.activeBase) {
          SiteService.activeBase = origin;
          console.info('active base -> ' + origin);
        }
        return r.html;""",
"""        if (origin.length > 0 && origin !== SiteService.activeBase) {
          SiteService.activeBase = origin;
          console.info('active base -> ' + origin);
        }
        DomainResolver.reportSuccess(origin);
        return r.html;""")

s = s.replace("""      } catch (e) {
        last = (e as Error).message;
        if (last.indexOf('Internal error') >= 0 || last.indexOf('imeout') >= 0) {""",
"""      } catch (e) {
        last = (e as Error).message;
        DomainResolver.reportFailure(seed);
        if (last.indexOf('Internal error') >= 0 || last.indexOf('imeout') >= 0) {""")

s = s.replace("""  private static looksLikeContent(html: string): boolean {
    return html.indexOf('post-card-container') >= 0 ||
      html.indexOf('itemprop="articleBody"') >= 0 ||
      html.indexOf('class="post-content"') >= 0;
  }""",
"""  private static looksLikeContent(html: string): boolean {
    return DomainResolver.isContent(html);
  }""")

s = s.replace("      tasks.push(SiteService.checkContentHost(candidates[i]));",
              "      tasks.push(DomainResolver.probeContent(candidates[i]));")

io.open(p, "w", encoding="utf-8").write(s)
print("siteservice refactored")
