import { unifiedDataChannel, uniformTypeDescriptor as utd } from '@kit.ArkData';
import { image } from '@kit.ImageKit';

export interface DroppedImage {
  uri?: string;
  pixelMap?: image.PixelMap;
}

export interface DroppedContent {
  text: string;
  images: DroppedImage[];
  skipped: boolean;
}

export function setTextDragData(event: DragEvent, text: string): void {
  if (!text) return;
  const record = new unifiedDataChannel.PlainText();
  record.textContent = text;
  record.abstract = text.replace(/\s+/g, ' ').trim().slice(0, 80);
  event.setData(new unifiedDataChannel.UnifiedData(record));
  event.dragBehavior = DragBehavior.COPY;
}

export function setImageDragData(event: DragEvent, uri: string): void {
  if (!uri) return;
  const record = new unifiedDataChannel.Image();
  record.imageUri = uri;
  event.setData(new unifiedDataChannel.UnifiedData(record));
  event.dragBehavior = DragBehavior.COPY;
}

export function setPixelMapDragData(event: DragEvent, pixelMap: image.PixelMap): void {
  const record = new unifiedDataChannel.UnifiedRecord(utd.UniformDataType.OPENHARMONY_PIXEL_MAP, pixelMap);
  event.setData(new unifiedDataChannel.UnifiedData(record));
  event.dragBehavior = DragBehavior.COPY;
}

export function readDroppedContent(data: unifiedDataChannel.UnifiedData): DroppedContent {
  const content: DroppedContent = { text: '', images: [], skipped: false };
  const textParts: string[] = [];
  for (const record of data.getRecords()) {
    try {
      const recordType = record.getType();
      const type = utd.getTypeDescriptor(recordType);
      const isPixelMap = recordType === utd.UniformDataType.OPENHARMONY_PIXEL_MAP;
      const isImage = recordType === utd.UniformDataType.IMAGE || type.belongsTo(utd.UniformDataType.IMAGE);
      const isLink = recordType === utd.UniformDataType.HYPERLINK;
      const isText = recordType === utd.UniformDataType.TEXT || type.belongsTo(utd.UniformDataType.TEXT);
      if (isPixelMap) {
        content.images.push({ pixelMap: record.getValue() as image.PixelMap });
      } else if (isImage) {
        const uri = (record as unifiedDataChannel.Image).imageUri || (record as unifiedDataChannel.File).uri;
        if (uri) content.images.push({ uri: uri });
        else content.skipped = true;
      } else if (isText || isLink) {
        const value = record.getValue();
        const text = isLink ? (record as unifiedDataChannel.Hyperlink).url :
          ((record as unifiedDataChannel.PlainText).textContent || (typeof value === 'string' ? value : ''));
        // 只使用 trim 判断是否为空，保留代码缩进和首尾换行。
        if (text.trim()) textParts.push(text);
        else content.skipped = true;
      } else {
        content.skipped = true;
      }
    } catch {
      content.skipped = true;
    }
  }
  content.text = textParts.join('\n\n');
  return content;
}
