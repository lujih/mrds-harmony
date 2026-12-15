import { C } from '../common/Theme';
import { CommentItem } from '../model/Models';
import { CommentRow } from './CommentRow';

class CommentSource implements IDataSource {
  private items: CommentItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): CommentItem {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const i: number = this.listeners.indexOf(listener);
    if (i >= 0) {
      this.listeners.splice(i, 1);
    }
  }

  setItems(items: CommentItem[]): void {
    this.items = items;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }
}

/** 站点评论列表：List + LazyForEach，按官方长列表规范渲染 */
@Component
export struct CommentList {
  @Prop @Watch('onCommentsChanged') comments: CommentItem[] = [];
  @Prop listHeight: number = 520;
  private source: CommentSource = new CommentSource();

  aboutToAppear(): void {
    this.source.setItems(this.comments);
  }

  onCommentsChanged(): void {
    this.source.setItems(this.comments);
  }

  build() {
    List({ space: 10 }) {
      LazyForEach(this.source, (c: CommentItem) => {
        ListItem() {
          CommentRow({ comment: c }).reuseId('comment-row')
        }
      }, (c: CommentItem) => c.id)
    }
    .width('100%')
    .height(this.listHeight)
    .cachedCount(4)
    .scrollBar(BarState.Off)
  }
}
