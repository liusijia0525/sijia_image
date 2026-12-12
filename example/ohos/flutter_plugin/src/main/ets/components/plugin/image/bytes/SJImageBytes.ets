import { image as ImageKit } from '@kit.ImageKit'
import { SJBaseImage } from '../SJBaseImage'
import { SJMultiFrameImage } from '../SJMultiFrameImage'
import { SJSingleFrameImage } from '../SJSingleFrameImage'
import SJImage from 'libsijia_image.so'

const TAG: string = 'SJImage'
const TAG1: string = 'SJImageBytes'

export class SJImageBytes {
  private img: SJBaseImage
  private pointer: number = 0
  private length: number = 0
  private rowBytes: number = 0
  private width: number = 0
  private height: number = 0
  private flutterPixelFormat: number = 0
  private released: boolean = false

  constructor(img: SJBaseImage) {
    this.img = img
    try {
      let bitmap: ImageKit.PixelMap | null = null
      if (img instanceof SJMultiFrameImage) {
        bitmap = img.firstFrame
      } else if (img instanceof SJSingleFrameImage) {
        bitmap = img.bitmap
      }
      if (bitmap === null || bitmap === undefined) {
        throw new Error('SJImageBytes requires an available PixelMap')
      }
      // Native 按行拷贝并去掉 DMA 对齐，返回前已经解锁 PixelMap。
      const pixels = SJImage.napiGetBitmapPixelsPtr(bitmap)
      this.pointer = pixels.pointer
      this.length = pixels.length
      this.rowBytes = pixels.rowBytes
      this.width = pixels.width
      this.height = pixels.height
      this.flutterPixelFormat = pixels.flutterPixelFormat
    } catch (e) {
      this.release()
      throw new Error(String(e))
    }
  }

  release(): void {
    if (this.released) {
      return
    }
    this.released = true
    const pointer = this.pointer
    this.pointer = 0
    try {
      if (pointer !== 0) {
        SJImage.napiReleaseBitmapPixelsPtr(pointer)
      }
    } finally {
      this.img.dispose()
    }
  }

  toMap(): Map<Object, Object> {
    if (this.released) {
      throw new Error('SJImageBytes has been released')
    }
    const map: Map<Object, Object> = new Map()
    map.set('pointer', this.pointer)
    map.set('length', this.length)
    map.set('width', this.width)
    map.set('height', this.height)
    map.set('rowBytes', this.rowBytes)
    map.set('flutterPixelFormat', this.flutterPixelFormat)
    return map
  }
}
