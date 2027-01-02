export const PRIVACY_POLICY_VERSION: string = '2027-01-02.1';
export const PRIVACY_POLICY_UPDATED_AT: string = '2027-01-02';

export interface PrivacyPolicyClause {
  title: string;
  body: string;
}

export interface PrivacyPolicyChapter {
  /** 两位序号，如 01 */
  no: string;
  /** 英文标记，如 DATA */
  en: string;
  /** 中文章节名 */
  title: string;
  clauses: PrivacyPolicyClause[];
}

const PRIVACY_POLICY_ACCEPT_BODY: string = '本说明随应用版本更新，当前政策版本为 ' + PRIVACY_POLICY_VERSION +
  '，更新与生效日期为 ' + PRIVACY_POLICY_UPDATED_AT +
  '。首次使用前会单独展示本说明，由你明确选择同意或不同意；拒绝时不会进入内容页或发起业务请求。政策版本更新后会重新征求同意。\n\n' +
  '本机保存的收藏、历史、离线内容与设置可通过系统“清除数据”、应用内删除入口或卸载应用删除。' +
  '清除应用数据会同时删除本机同意记录，下次启动会重新展示隐私选择页；重新同意前不会初始化内容页或发起业务请求。';

export const PRIVACY_POLICY_CHAPTERS: PrivacyPolicyChapter[] = [
  {
    no: '01',
    en: 'DATA',
    title: '本机数据与权限',
    clauses: [
      {
        title: '本机保存的数据',
        body: '收藏、浏览历史、搜索记录、线路选择、代理地址、播放进度、诊断计数仅保存在本机应用沙箱（Preferences / 缓存目录）。客户端没有账号体系，不上传、不备份这些数据。'
      },
      {
        title: '权限用途',
        body: 'ohos.permission.INTERNET：访问站点页面、图床与视频流；ohos.permission.GET_NETWORK_INFO：供系统下载器识别当前网络类型，仅在开启「仅 Wi-Fi 下载」时避免使用蜂窝流量；ohos.permission.VIBRATE：收藏、复制等操作提供 12ms 轻触感反馈；ohos.permission.PRIVACY_WINDOW：仅在直接上滑进入多任务或切到后台时临时开启系统隐私保护，让最近任务卡片不显示页面内容，回到前台立即关闭，不影响前台截屏、录屏。可在「设置 → 隐私 → 后台隐私保护」关闭该保护。应用不申请通讯录、相册、位置、麦克风、摄像头等权限。'
      },
      {
        title: '网络代理',
        body: '「设置 → 网络 → HTTP 代理」中的地址与端口只保存在本机，由你主动填写；开启后请求经你指定的代理转发。请只使用你信任的代理。'
      }
    ]
  },
  {
    no: '02',
    en: 'NETWORK',
    title: '第三方请求',
    clauses: [
      {
        title: '请求会带什么',
        body: '浏览内容时，站点、图床与视频 CDN 会收到常规请求信息：IP 地址、User-Agent、所访问的页面与资源路径。' +
          '你主动搜索时，编码后的搜索词会随搜索路径发送给内容站点；你主动发表评论时，昵称和评论正文会提交给内容站点并可能对其他用户可见。' +
          '这些是完成你主动请求所必需的数据，客户端不额外添加设备标识。'
      },
      {
        title: '没有第三方 SDK',
        body: '客户端不集成广告 SDK、统计 SDK 或第三方登录 SDK，不向广告或统计方回传收藏、历史与搜索词。' +
          '但请注意：你主动发起的搜索请求会把搜索词发送给内容站点，评论会把昵称和正文提交给内容站点；这些内容会离开本机，而不是仅保存在本地。'
      },
      {
        title: '同意前不发起业务请求',
        body: '在你明确同意本说明前，应用不会初始化内容浏览、线路配置刷新、离线队列恢复或下载服务，也不会向内容站点、图床、配置托管地址或更新接口发起请求。'
      }
    ]
  },
  {
    no: '03',
    en: 'CONTENT',
    title: '内容与版权',
    clauses: [
      {
        title: '内容声明',
        body: '应用仅提供浏览能力，图文与视频内容由「每日大赛」站点及原作者提供，版权归其所有。内容含成人向信息，仅面向 18 周岁以上用户；请遵守所在地法律法规。'
      },
      {
        title: '不做二次分发',
        body: '客户端不转存、不二次分发站点内容；离线缓存只用于本机播放，可在「设置 → 数据」中逐条删除。'
      }
    ]
  },
  {
    no: '04',
    en: 'CONTACT',
    title: '投诉与联系',
    clauses: [
      {
        title: '投诉与联系',
        body: '应用维护者的隐私咨询与投诉渠道：https://github.com/lujih/mrds-harmony/issues 。' +
          '如认为某条内容侵犯你的权益，请通过「每日大赛」站点公布的官方渠道联系内容提供方处理；客户端不存储、不二次分发站点内容。'
      }
    ]
  },
  {
    no: '05',
    en: 'DELETE',
    title: '数据删除',
    clauses: [
      {
        title: '数据删除',
        body: '可在「设置 → 数据」中清除浏览历史、搜索记录与页面缓存；卸载应用会删除全部本地数据。系统设置中的“清除数据”会同时清除隐私同意记录，下次启动需要重新选择。'
      }
    ]
  },
  {
    no: '06',
    en: 'VERSION',
    title: '版本与生效',
    clauses: [
      {
        title: '同意、拒绝与版本更新',
        body: PRIVACY_POLICY_ACCEPT_BODY
      }
    ]
  }
];
