import { image } from '@kit.ImageKit'
import { SJBaseImage } from './SJBaseImage'

export class SJSingleFrameImage extends SJBaseImage {
  public bitmap: image.PixelMap | null = null
  public readonly bitmapInfo: image.ImageInfo

  constructor(bitmap: image.PixelMap) {
    super()
    this.bitmap = bitmap
    this.bitmapInfo = bitmap.getImageInfoSync()
  }

  public dispose(): void {
    this.release()
  }

  public async release(): Promise<void> {
    const bitmap = this.bitmap
    // 在 await 前移交所有权，重复 dispose 不再释放同一个 PixelMap。
    this.bitmap = null
    if (bitmap !== null) {
      try {
        await bitmap.release()
      } catch (_e) {
      }
    }
  }

  public getWidth(): number {
    if (this.bitmap === null) {
      return 0
    }

    return this.bitmapInfo.size.width
  }

  public getHeight(): number {
    if (this.bitmap === null) {
      return 0
    }

    return this.bitmapInfo.size.height
  }

  public getMimeType(): string {
    return this.bitmapInfo.mimeType
  }

  private draw(): void {
    const settings: RenderingContextSettings = new RenderingContextSettings(true)
    const context: CanvasRenderingContext2D = new CanvasRenderingContext2D(settings)
    const img: ImageBitmap = new ImageBitmap(this.bitmap!)
    context.drawImage(img, 0, 0, 500, 500, 0, 0, 400, 200)
  }
}
