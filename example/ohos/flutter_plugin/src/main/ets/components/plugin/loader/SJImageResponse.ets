import { SJImageRequest } from './SJImageRequest'
import { SJMultiFrameImage } from '../image/SJMultiFrameImage'
import { SJSingleFrameImage } from '../image/SJSingleFrameImage'

export class SJImageResponse {
  public readonly request: SJImageRequest
  public multiFrameImage: SJMultiFrameImage | null = null
  public singleFrameImage: SJSingleFrameImage | null = null
  public imageLocalPath: string = ''
  public error: string = ''
  public executed: number = 0

  constructor(request: SJImageRequest) {
    this.request = request
  }
}
