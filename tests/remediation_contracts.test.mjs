// 审查整改回归守卫：锁定隐私门、事务持久化、下载策略、窗口可见性与日志脱敏。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (path) => fs.readFileSync(join(root, path), 'utf8');

const contracts = read('tests/source_contracts.test.mjs');
const profile = read('MrdsApp/build-profile.example.json5');
const store = read('MrdsApp/entry/src/main/ets/service/Store.ets');
const resolver = read('MrdsApp/entry/src/main/ets/service/DomainResolver.ets');
const settings = read('MrdsApp/entry/src/main/ets/pages/SettingsPage.ets');
const ability = read('MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets');
const runtime = read('MrdsApp/entry/src/main/ets/service/AppRuntime.ets');
const index = read('MrdsApp/entry/src/main/ets/pages/Index.ets');
const privacy = read('MrdsApp/entry/src/main/ets/pages/PrivacyPage.ets');
const privacyPolicy = read('MrdsApp/entry/src/main/ets/common/PrivacyPolicy.ets');
const download = read('MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets');
const offline = read('MrdsApp/entry/src/main/ets/pages/OfflineVideoPage.ets');
const card = read('MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets');
const engine = read('MrdsApp/entry/src/main/ets/player/PlayerEngine.ets');
const navModel = read('MrdsApp/entry/src/main/ets/model/Nav.ets');
const http = read('MrdsApp/entry/src/main/ets/net/HttpClient.ets');
const image = read('MrdsApp/entry/src/main/ets/service/ImageLoader.ets');
const player = read('MrdsApp/entry/src/main/ets/pages/PlayerPage.ets');
const progressView = read('MrdsApp/entry/src/main/ets/view/DownloadProgressView.ets');

assert.match(contracts, /assert\[name\] = \(\.\.\.args\) => \{[\s\S]*?return true;/);
assert.match(contracts, /assert\.notEqual\(result, false/);
assert.match(profile, /targetSdkVersion:\s*'26\.0\.0'/);
assert.match(profile, /compatibleSdkVersion:\s*'6\.0\.0\(20\)'/);

assert.match(store, /private static async writeSnapshot\(key: string, nextRaw: string, previousRaw: string\)/);
assert.match(store, /await Store\.writeSnapshot\('favorites', JSON\.stringify\(next\), JSON\.stringify\(Store\.favs\)\);\s*Store\.favs = next;/);
assert.match(store, /static async clearFavorites\(\): Promise<void>/);
assert.match(store, /static async applyResolvedRoute\(baseUrl: string, clearCustom: boolean\): Promise<void>/);
assert.match(store, /private static normalizeItem\(raw: PostItem\): PostItem \| null/);
assert.match(store, /if \(typeof row === 'string'\)/);
assert.match(store, /static async setBase\(url: string\): Promise<void> \{\s*await Store\.persistValue\('baseUrl', url\);\s*AppStorage\.setOrCreate<string>\('baseUrl', url\);/);
assert.match(store, /static async setProxy\(enabled: boolean, host: string, port: number\): Promise<void> \{[\s\S]*?await Store\.pref\.flush\(\);[\s\S]*?AppStorage\.setOrCreate<boolean>\('proxyEnabled', enabled\);/);
assert.match(resolver, /static async routes\(force: boolean = false, ignoreCustom: boolean = false/);
assert.match(settings, /await Store\.applyResolvedRoute\(picked, Store\.customLine\(\)\.length > 0\);/);
assert.match(settings, /finally \{\s*this\.discovering = false;/);
assert.match(settings, /finally \{\s*this\.probing = false;/);
assert.match(settings, /finally \{\s*this\.batchCacheRunning = false;/);

assert.match(runtime, /ParserConfig\.init\(context\)[\s\S]*?RouteConfig\.init\(context\)[\s\S]*?DomainResolver\.init\(context\)/);
assert.doesNotMatch(ability, /ParserConfig\.init|RouteConfig\.init|DomainResolver\.init|VideoDownloadService\.init/);
assert.match(index, /if \(!this\.privacyAccepted\) \{[\s\S]*?PrivacyGate\(/);
assert.match(index, /ConsentStore\.accept\(ctx, PRIVACY_POLICY_VERSION\)/);
assert.match(privacy, /PRIVACY_POLICY_CHAPTERS/);
assert.match(read('MrdsApp/entry/src/main/ets/view/PrivacyGate.ets'), /不同意并退出/);
assert.match(privacyPolicy, /编码后的搜索词会随搜索路径发送给内容站点/);
assert.match(privacyPolicy, /昵称和评论正文会提交给内容站点/);
assert.match(privacyPolicy, /https:\/\/github\.com\/lujih\/mrds-harmony\/issues/);

assert.match(ability, /AppStorage\.setOrCreate<boolean>\('windowVisible', false\)/);
assert.match(ability, /AppStorage\.setOrCreate<boolean>\('appForeground', false\)/);
assert.match(ability, /onWindowStageWillDestroy\(windowStage: window\.WindowStage\): void/);
assert.match(ability, /stage\.off\('windowStageLifecycleEvent', stageHandler\)/);
assert.match(ability, /win\.off\('avoidAreaChange', handler\)/);
assert.match(ability, /private isStageActive\(seq: number\): boolean/);
assert.doesNotMatch(ability, /store ready, base=/);
assert.match(card, /@StorageProp\('appForeground'\)[\s\S]*?@StorageProp\('windowVisible'\)/);
assert.match(card, /!this\.privacyMask && this\.appForeground && this\.windowVisible/);

assert.match(download, /static setWifiOnly\(onlyWifi: boolean\): boolean/);
assert.match(download, /allowsCellularAccess\(!onlyWifi\)[\s\S]*?catch \(e\) \{[\s\S]*?allowsCellularAccess\(!previous\)/);
assert.match(download, /if \(onlyWifi\) \{\s*VideoDownloadService\.pauseAll\(\);/);
assert.match(offline, /if \(VideoDownloadService\.setWifiOnly\(next\)\)/);
assert.match(offline, /Math\.round\(task\.progress \* 1000\)/);
assert.match(download, /@ObservedV2\s+export class VideoDownload/);
assert.match(download, /@Trace progress: number = 0;/);
assert.match(download, /private static async copyDirAsync\(src: string, dst: string\): Promise<void>/);
assert.match(download, /await VideoDownloadService\.copyDirAsync\(cache, staging\);/);
assert.match(download, /await fs\.rename\(staging, target\);/);
assert.match(download, /private static async poll\(\): Promise<void>/);
assert.match(download, /await VideoDownloadService\.dirSizeAsync\(t\.cache\)/);
assert.match(download, /private static async recover\(tasks: VideoDownload\[\], mgr: media\.AVDownloaderManager \| null,\s*isActive: \(\) => boolean, token: number\): Promise<DownloadRestoreResult \| null>/);
assert.match(download, /await VideoDownloadService\.dirSizeAsync\(t\.dir\)/);
assert.match(download, /await VideoDownloadService\.recover\(loadedTasks, mgr, isActive, token\);/);
assert.match(download, /static async cleanupOrphans\(\): Promise<number>/);
assert.match(download, /await VideoDownloadService\.removeDirAsync\(p\)/);
assert.match(download, /static async removeMissingFiles\(\): Promise<void>/);
assert.match(offline, /private async cleanupOrphans\(\): Promise<void>/);
assert.match(download, /private static enqueueWrite\(task: \(\) => Promise<void>\): Promise<void>/);
assert.match(download, /private static async writeTextAsync\(path: string, text: string\): Promise<void>/);
assert.match(download, /await fs\.write\(file\.fd, text\);/);
assert.match(download, /private static async writeBytesAsync\(path: string, data: ArrayBuffer\): Promise<void>/);
assert.match(download, /private static async load\(isActive: \(\) => boolean,\s*token: number\): Promise<VideoDownload\[\] \| null>/);
assert.match(download, /await fs\.readText\(VideoDownloadService\.tasksPath\(\)\)/);
assert.match(download, /private static async loadSettings\(isActive: \(\) => boolean,\s*token: number\): Promise<boolean \| null>/);
assert.match(download, /await VideoDownloadService\.loadSettings\(isActive, token\);[\s\S]*?await VideoDownloadService\.load\(isActive, token\);/);
assert.match(download, /private static serializeTasks\(\): string/);
assert.doesNotMatch(download, /JSON\.stringify\(VideoDownloadService\.tasks\)/);
assert.match(download, /static async playlistOfAsync\(itemId: string, videoIndex: number = 0\): Promise<string>/);
assert.match(download, /private static async findFileAsync\(path: string, suffix: string, depth: number\): Promise<string>/);
assert.match(download, /static async keyReadyOfAsync\(itemId: string, videoIndex: number = 0\): Promise<boolean>/);
assert.match(download, /@Trace keyReady: boolean = false;/);
assert.match(download, /return t === null \|\| t\.keyReady;/);
assert.match(download, /private static async cacheKey\(dir: string\): Promise<boolean> \{[\s\S]*?await fs\.readText\(list\)/);
assert.match(offline, /private async openTask\(task: VideoDownload\): Promise<void>/);
assert.doesNotMatch(download, /private static findFile\(path: string/);
assert.doesNotMatch(download, /private static keyReady\(t: VideoDownload/);
assert.doesNotMatch(download, /private static copyDir\(src: string, dst: string\)/);
assert.doesNotMatch(download, /static dirOf\(itemId: string/);
assert.match(progressView, /@ComponentV2\s+export struct DownloadProgressView/);
assert.match(progressView, /@Require @Param task: VideoDownload;/);
assert.match(progressView, /this\.task\.progress/);
assert.match(offline, /DownloadProgressView\(\{ task: task \}\)/);

assert.match(http, /http hop[\s\S]*?originOf\(current\)/);
assert.doesNotMatch(http, /console\.info\('http cache fallback: ' \+ cacheKey\)/);
assert.doesNotMatch(image, /image retry ' \+ attempt \+ ' ' \+ url/);
assert.doesNotMatch(image, /await ImageLoader\.enforceDiskLimit\(target\)/);
assert.match(image, /MRDS_IMAGE_LOW_DISK_BYTES: number = 112 \* 1024 \* 1024/);
assert.match(image, /private static noteDiskWrite\(protectedPath: string, bytes: number\): void/);
assert.match(image, /private static scheduleDiskSweep\(protectedPath: string\): void/);
assert.match(image, /private static async runDiskSweep\(protectedPath: string\): Promise<void>/);
assert.match(player, /aboutToDisappear\(\): void \{[\s\S]*?this\.disposed = true;/);
const disappearAt = player.indexOf('aboutToDisappear(): void {');
const syncAt = player.indexOf('private syncFromEngine', disappearAt);
assert.ok(disappearAt >= 0 && syncAt > disappearAt);
assert.ok(!player.slice(disappearAt, syncAt).includes('panelOpen = false'));

// 在线播放韧性：前台自愈窗口可见性；时效签名地址失败后重新解析最新视频地址并重试一次。
assert.match(ability, /onBackground\(\): void \{[\s\S]*?AppStorage\.setOrCreate<boolean>\('windowVisible', false\)/);
assert.match(ability, /onForeground\(\): void \{[\s\S]*?AppStorage\.setOrCreate<boolean>\('windowVisible', true\);[\s\S]*?AppStorage\.setOrCreate<boolean>\('showPrivacyMask', false\)/);
assert.match(engine, /retryWithUrl\(url: string\): void \{[\s\S]*?this\.url = url;[\s\S]*?this\.retry\(\);/);
assert.match(card, /private refreshExpiredUrl\(\): void \{[\s\S]*?SiteService\.loadVideoUrls\(this\.itemUrl\)[\s\S]*?e\.retryWithUrl\(next\);/);
assert.match(card, /if \(nextPhase === PlayerPhase\.ERROR\) \{\s*this\.refreshExpiredUrl\(\);\s*\}/);
assert.match(player, /private refreshOnlineUrlOnce\(\): void \{[\s\S]*?SiteService\.loadVideoUrls\(this\.pageUrl\)[\s\S]*?e\.retryWithUrl\(next\);/);
assert.match(player, /if \(next === PlayerPhase\.ERROR\) \{[\s\S]*?this\.refreshOnlineUrlOnce\(\);/);
assert.match(navModel, /pageUrl: string = '';[\s\S]*?videoIndex: number = 0;/);

// 行为测试必须留在 npm test 门禁里，避免只新增文件却从未执行。
const pkg = JSON.parse(read('package.json'));
assert.match(pkg.scripts.test, /node tests\/store-transactions\.test\.mjs/);
assert.match(pkg.scripts.test, /node tests\/entry-lifecycle\.test\.mjs/);
assert.match(pkg.scripts.test, /node tests\/download-policy\.test\.mjs/);
assert.match(pkg.scripts.test, /node tests\/image-cache-maintenance\.test\.mjs/);

console.log('remediation contracts PASS');
