import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';

interface CacheMeta {
  etag: string;
  lastModified: string;
  savedAt: number;
  url: string;
}

interface HttpCachePageGroup {
  key: string;
  size: number;
  savedAt: number;
}

export class CachedPage {
  body: string = '';
  etag: string = '';
  lastModified: string = '';
  savedAt: number = 0;
  url: string = '';
}

/**
 * 页面级 HTTP 缓存：
 * - 以「路径」为 key（跨域名轮换复用同一份内容）；
 * - 保存 ETag / Last-Modified，请求时做条件 GET，304 直接复用；
 * - 无验证器时按 maxAge 兜底，网络失败时可在 24h 内离线回退。
 */
export class HttpCache {
  private static dir: string = '';
  private static readonly MAX_FALLBACK_MS: number = 24 * 60 * 60 * 1000;
  private static readonly MAX_TOTAL_BYTES: number = 80 * 1024 * 1024;
  private static writeSeq: number = 0;
  private static writeChain: Promise<void> =
    new Promise<void>((resolve: () => void) => {
      resolve();
    });

  static init(ctx: common.UIAbilityContext): void {
    try {
      const dir: string = ctx.cacheDir + '/http';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
      HttpCache.dir = dir;
    } catch (e) {
      console.warn('HttpCache init failed: ' + JSON.stringify(e));
    }
  }

  static async read(key: string, maxAgeMs: number = HttpCache.MAX_FALLBACK_MS): Promise<CachedPage | null> {
    if (HttpCache.dir.length === 0 || key.length === 0) {
      return null;
    }
    try {
      const metaPath: string = HttpCache.metaPath(key);
      const bodyPath: string = HttpCache.bodyPath(key);
      if (!await fs.access(metaPath) || !await fs.access(bodyPath)) {
        return null;
      }
      const parsedMeta: CacheMeta | null = JSON.parse(await fs.readText(metaPath)) as CacheMeta | null;
      if (parsedMeta === null || parsedMeta === undefined || typeof parsedMeta.savedAt !== 'number') {
        return null;
      }
      const meta: CacheMeta = parsedMeta;
      if (Date.now() - meta.savedAt > maxAgeMs) {
        return null;
      }
      const body: string = await fs.readText(bodyPath);
      if (body.length < 100) {
        return null;
      }
      const page: CachedPage = new CachedPage();
      page.body = body;
      page.etag = typeof meta.etag === 'string' ? meta.etag : '';
      page.lastModified = typeof meta.lastModified === 'string' ? meta.lastModified : '';
      page.savedAt = meta.savedAt;
      page.url = typeof meta.url === 'string' ? meta.url : '';
      return page;
    } catch (e) {
      return null;
    }
  }

  static async write(key: string, body: string, etag: string, lastModified: string, url: string): Promise<void> {
    if (HttpCache.dir.length === 0 || key.length === 0 || body.length < 100) {
      return;
    }
    // 同进程写入串行化：避免两个同 key 请求的 body/meta rename 交错成不同版本。
    const task: Promise<void> = HttpCache.writeChain.then(async (): Promise<void> => {
      await HttpCache.writeLocked(key, body, etag, lastModified, url);
    });
    HttpCache.writeChain = task.catch((_e: Error) => {
    });
    await task;
  }

  private static async writeLocked(key: string, body: string, etag: string,
    lastModified: string, url: string): Promise<void> {
    try {
      const savedAt: number = Date.now();
      const meta: CacheMeta = {
        etag: etag,
        lastModified: lastModified,
        savedAt: savedAt,
        url: url
      };
      const metaPath: string = HttpCache.metaPath(key);
      const bodyPath: string = HttpCache.bodyPath(key);
      // 每个写入者使用唯一临时文件，避免同 key 并发请求互相截断/覆盖。
      const generation: string = savedAt.toString() + '-' +
        (++HttpCache.writeSeq).toString() + '-' + Math.floor(Math.random() * 1000000).toString();
      const tmpBody: string = bodyPath + '.' + generation + '.tmp';
      const tmpMeta: string = metaPath + '.' + generation + '.tmp';
      let bodyWritten: boolean = false;
      let metaWritten: boolean = false;
      try {
        // 先把完整 body 落到唯一临时文件，再写 meta，最后 meta 作为提交标记。
        await HttpCache.writeTmp(tmpBody, body);
        bodyWritten = true;
        await HttpCache.writeTmp(tmpMeta, JSON.stringify(meta));
        metaWritten = true;
        if (await HttpCache.isOlderGeneration(metaPath, generation)) {
          metaWritten = false;
          await HttpCache.unlinkQuietly(tmpMeta);
          return;
        }
        await fs.rename(tmpBody, bodyPath);
        bodyWritten = false;
        // 极端并发下若已有更新世代的 meta，不要让旧请求把它回退。
        if (await HttpCache.isOlderGeneration(metaPath, generation)) {
          metaWritten = false;
          await HttpCache.unlinkQuietly(tmpMeta);
          return;
        }
        await fs.rename(tmpMeta, metaPath);
        metaWritten = false;
      } finally {
        if (bodyWritten) {
          await HttpCache.unlinkQuietly(tmpBody);
        }
        if (metaWritten) {
          await HttpCache.unlinkQuietly(tmpMeta);
        }
      }
      if (HttpCache.size() > HttpCache.MAX_TOTAL_BYTES) {
        await HttpCache.trimToLimit();
      }
    } catch (e) {
      console.warn('HttpCache write failed: ' + JSON.stringify(e));
    }
  }

  private static async writeTmp(path: string, text: string): Promise<void> {
    let file: fs.File | null = null;
    let ok: boolean = false;
    try {
    file = await fs.open(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    await fs.write(file.fd, text);
    ok = true;
    } catch (e) {
      console.warn('HttpCache tmp write failed: ' + JSON.stringify(e));
    } finally {
      if (file !== null) {
        try {
          await fs.close(file);
        } catch (e) {
          console.warn('HttpCache close failed: ' + JSON.stringify(e));
        }
      }
      if (!ok) {
        await HttpCache.unlinkQuietly(path);
      }
    }
  }

  private static async unlinkQuietly(path: string): Promise<void> {
    try {
      if (await fs.access(path)) {
        await fs.unlink(path);
      }
    } catch (e) {
    }
  }

  private static async isOlderGeneration(metaPath: string, generation: string): Promise<boolean> {
    try {
      if (!await fs.access(metaPath)) {
        return false;
      }
      const existing: string | null = await fs.readText(metaPath);
      if (existing === null || existing.length === 0) {
        return false;
      }
      const oldMeta: CacheMeta | null = JSON.parse(existing) as CacheMeta | null;
      if (oldMeta === null || oldMeta === undefined || typeof oldMeta.savedAt !== 'number') {
        return false;
      }
      const incomingAt: number = parseInt(generation.split('-')[0], 10);
      return oldMeta.savedAt > incomingAt;
    } catch (e) {
      return false;
    }
  }

  /**
   * 超过 80MB 时按旧到新剔除缓存条目（每个条目的 body + meta 为一组）。
   * 每组按 meta.savedAt 排序，缺失/损坏的 meta 回退到文件 mtime。
   */
  private static async trimToLimit(): Promise<void> {
    if (HttpCache.dir.length === 0) {
      return;
    }
    try {
      let total: number = HttpCache.size();
      if (total <= HttpCache.MAX_TOTAL_BYTES) {
        return;
      }
      const files: string[] = fs.listFileSync(HttpCache.dir);
      const groups: HttpCachePageGroup[] = [];
      for (let i = 0; i < files.length; i++) {
        const name: string = files[i];
        if (!name.endsWith('.meta') && !name.endsWith('.html')) {
          continue;
        }
        const key: string = name.substring(0, name.length - 5);
        if (key.length === 0) {
          continue;
        }
        let found: HttpCachePageGroup | null = null;
        for (let g = 0; g < groups.length; g++) {
          if (groups[g].key === key) {
            found = groups[g];
            break;
          }
        }
        if (found === null) {
          const path: string = HttpCache.dir + '/' + name;
          const stat = fs.statSync(path);
          let savedAt: number = stat.mtime * 1000;
          if (name.endsWith('.meta')) {
            try {
              const rawMeta: CacheMeta | null =
                JSON.parse(fs.readTextSync(path)) as CacheMeta | null;
              if (rawMeta !== null && rawMeta !== undefined &&
                typeof rawMeta.savedAt === 'number') {
                savedAt = rawMeta.savedAt;
              }
            } catch (e) {
            }
          }
          const created: HttpCachePageGroup = {
            key: key,
            size: stat.size,
            savedAt: savedAt
          };
          groups.push(created);
        } else {
          found.size += fs.statSync(HttpCache.dir + '/' + name).size;
        }
      }
      groups.sort((a: HttpCachePageGroup, b: HttpCachePageGroup) => a.savedAt - b.savedAt);
      for (let i = 0; i < groups.length && total > HttpCache.MAX_TOTAL_BYTES; i++) {
        const key: string = groups[i].key;
        await HttpCache.unlinkQuietly(HttpCache.dir + '/' + key + '.html');
        await HttpCache.unlinkQuietly(HttpCache.dir + '/' + key + '.meta');
        total -= groups[i].size;
        if (total < 0) {
          total = 0;
        }
      }
    } catch (e) {
      console.warn('HttpCache trim failed: ' + JSON.stringify(e));
    }
  }

  /** 删除全部缓存，返回删除的文件数 */
  static clear(): number {
    if (HttpCache.dir.length === 0) {
      return 0;
    }
    let count: number = 0;
    try {
      const files: string[] = fs.listFileSync(HttpCache.dir);
      for (let i = 0; i < files.length; i++) {
        try {
          fs.unlinkSync(HttpCache.dir + '/' + files[i]);
          count++;
        } catch (e) {
          console.warn('HttpCache clear item failed: ' + JSON.stringify(e));
        }
      }
    } catch (e) {
      console.warn('HttpCache clear failed: ' + JSON.stringify(e));
    }
    return count;
  }

  static size(): number {
    if (HttpCache.dir.length === 0) {
      return 0;
    }
    let total: number = 0;
    try {
      const files: string[] = fs.listFileSync(HttpCache.dir);
      for (let i = 0; i < files.length; i++) {
        try {
          total += fs.statSync(HttpCache.dir + '/' + files[i]).size;
        } catch (e) {
        }
      }
    } catch (e) {
      return 0;
    }
    return total;
  }

  private static hash(key: string): string {
    // 64 位 FNV（两路不同种子），降低 path-only key 的碰撞概率
    let h1: number = 0x811c9dc5;
    let h2: number = 0x9e3779b9;
    for (let i = 0; i < key.length; i++) {
      const code: number = key.charCodeAt(i);
      h1 = (h1 ^ code) >>> 0;
      h1 = (h1 * 0x01000193) >>> 0;
      h2 = (h2 ^ code) >>> 0;
      h2 = (h2 * 0x85ebca6b) >>> 0;
    }
    return h1.toString(16) + h2.toString(16);
  }

  private static metaPath(key: string): string {
    return HttpCache.dir + '/' + HttpCache.hash(key) + '.meta';
  }

  private static bodyPath(key: string): string {
    return HttpCache.dir + '/' + HttpCache.hash(key) + '.html';
  }
}
