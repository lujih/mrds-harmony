import { CommentItem } from '../model/Models';
import { CommentRow } from './CommentRow';

/**
 * 站点评论列表：评论数量有限（顶层常为个位数），直接随详情页外层滚动自然展开，
 * 不再用固定高度的内部 List 造成嵌套滚动；展开子回复后高度随内容增长。
 */
@Component
export struct CommentList {
  @Prop comments: CommentItem[] = [];

  build() {
    Column({ space: 10 }) {
      ForEach(this.comments, (c: CommentItem) => {
        CommentRow({ comment: c })
      }, (c: CommentItem) => c.id)
    }
    .width('100%')
  }
}
