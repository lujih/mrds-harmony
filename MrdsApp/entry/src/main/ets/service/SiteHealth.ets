import { DomainResolver } from './DomainResolver';
import { SiteService } from './SiteService';
import { Store } from './Store';

export class HealthItem {
  origin: string = '';
  ok: boolean = false;
  latency: number = 0;
}

export class HealthReport {
  items: HealthItem[] = [];
  best: string = '';
  message: string = '';
}

/**
 * 站点健康检查：并发探测当前线路/种子/用户线路，
 * 找到可用内容域后切过去并清空会话缓存（自动换线）。
 */
export class SiteHealth {
  static async checkAndHeal(): Promise<HealthReport> {
    const report: HealthReport = new HealthReport();
    const candidates: string[] = [];
    const routes: string[] = DomainResolver.cachedRoutes();
    for (let i = 0; i < routes.length; i++) {
      if (candidates.indexOf(routes[i]) < 0) {
        candidates.push(routes[i]);
      }
    }
    for (let i = 0; i < Store.SEEDS.length && candidates.length < 10; i++) {
      if (candidates.indexOf(Store.SEEDS[i]) < 0) {
        candidates.push(Store.SEEDS[i]);
      }
    }
    if (candidates.indexOf(Store.baseUrl()) < 0) {
      candidates.push(Store.baseUrl());
    }
    const tasks: Promise<HealthItem>[] = [];
    for (let i = 0; i < candidates.length; i++) {
      tasks.push(SiteHealth.probe(candidates[i]));
    }
    const items: HealthItem[] = await Promise.all(tasks);
    let best: string = '';
    let bestLatency: number = 0;
    for (let i = 0; i < items.length; i++) {
      report.items.push(items[i]);
      if (items[i].ok && (best.length === 0 || items[i].latency < bestLatency)) {
        best = items[i].origin;
        bestLatency = items[i].latency;
      }
    }
    report.best = best;
    if (best.length > 0) {
      await Store.setBase(best);
      SiteService.resetSession();
      report.message = '可用 ' + SiteHealth.okCount(report).toString() + '/' + items.length.toString() +
        ' 条线路，已切换到 ' + best.replace('https://', '');
    } else {
      report.message = '未找到可用线路（' + items.length.toString() + ' 条全部失败）';
    }
    return report;
  }

  private static okCount(report: HealthReport): number {
    let n: number = 0;
    for (let i = 0; i < report.items.length; i++) {
      if (report.items[i].ok) {
        n++;
      }
    }
    return n;
  }

  private static async probe(origin: string): Promise<HealthItem> {
    const item: HealthItem = new HealthItem();
    item.origin = origin;
    const start: number = Date.now();
    try {
      const found: string = await DomainResolver.probeContent(origin);
      item.ok = found.length > 0;
    } catch (e) {
      item.ok = false;
    }
    item.latency = Date.now() - start;
    return item;
  }
}
