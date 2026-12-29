# 性能与稳定性：图片缓存与离线重试（v2.13）

## 1. 图片缓存加内存压力联动

`ImageLoader` 原有双预算（`MAX_MEM = 36` 张 / `MAX_BYTES = 64MB`）按 LRU 淘汰，但**只在自己的 put 时触发**，系统内存告警时不会主动让位。

新增：

```ts
// ImageLoader
static trimToBytes(limit: number): void { /* 按字节淘汰，保留最近使用 */ }

// EntryAbility
onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
  if (level >= MEMORY_LEVEL_CRITICAL) ImageLoader.releaseAll();
  else if (level >= MEMORY_LEVEL_MODERATE) ImageLoader.trimToBytes(16 * 1024 * 1024);
}
```

- 中等压力：压到 16MB，只影响已滑出视口的图；
- 严重压力：整体释放，`NetImage` 会走「点击重试 / 重新加载」路径；
- 保持原有策略：淘汰只从 LRU 移除引用，不强制 `release()`（PixelMap 可能仍被可见 `Image` 持有，强释放会出现空白格）。

**压力验证**：真机连续 8 次下拉 + 6 次上滑快速滚动，列表图片全部正常加载、无空白、无崩溃（`design/verify/v210/mem-stress.png`）。

## 2. 离线缓存失败重试

原实现：`cacheJob` 失败即 `return false`，`run()` 无论成败都把任务移出队列——弱网下一次失败等于放弃。

改为：

- `OfflineJob` 增加 `attempts`；
- 失败时 `attempts++`，`< 3` 则 `status = 'queued'` 保留任务，`run()` 以 `2s × attempts` 退避后重试；
- 三次仍失败 → `status = 'failed'` 并打印日志，任务移出队列，不阻塞后续任务；
- 成功 → `status = 'done'`。

退避等待用 `await sleep(2000 * attempts)`，不占用 worker 忙等；重试期间队列与进度继续通过 `AppStorage` 暴露给设置页。

**验证**：`devecocli build` 通过；重试路径需要弱网环境触发，未做真机故障注入（当前网络稳定，代理开关对请求链路不生效的问题仍未查）。

## 3. 后续可做

1. `ImageLoader` 的 `bytes` 计量在「不 release」策略下是**引用预算**而非真实占用，若要精确可定期采样 `getPixelBytesNumber` 校准；
2. 离线队列可加「仅 Wi-Fi 缓存」开关；
3. 视频缓存（`VideoDownloadService`）目前是关闭状态，恢复时需要同样的重试策略。
