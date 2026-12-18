import { SJImageRequest } from './SJImageRequest'
import { SJImageResponse } from './SJImageResponse'

export { SJImageRequest } from './SJImageRequest'

export { SJImageResponse } from './SJImageResponse'

export { SJMultiFrameImage } from '../image/SJMultiFrameImage'

export { SJSingleFrameImage } from '../image/SJSingleFrameImage'

export type SJLoadImageCallback = (response: SJImageResponse) => void

export type SJGetImageLocalPathCallback = (error: string, path: string) => void

export class SJImageLoader {
  public static loadImageDelegate: SJLoadImageDelegate | null = null
  public static getImageLocalPathDelegate: SJGetImageLocalPathDelegate | null = null
}

export interface SJLoadImageDelegate {
  load(request: SJImageRequest, callback: SJLoadImageCallback): void
}

export interface SJGetImageLocalPathDelegate {
  getImageLocalPath(request: SJImageRequest, callback: SJGetImageLocalPathCallback): void
}
