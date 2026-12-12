export class SJImageRequest {
  readonly pluginId: string
  readonly requestId: string
  readonly url: string
  readonly width: number
  readonly height: number
  readonly scale: number
  readonly flutterPackageName: string

  constructor(pluginId: string, requestId: string, url: string, width: number, height: number, scale: number, flutterPackageName: string) {
    this.pluginId = pluginId
    this.requestId = requestId
    this.url = url
    this.width = width
    this.height = height
    this.scale = scale
    this.flutterPackageName = flutterPackageName
  }

  public uniqueKey(): string {
    return `${this.pluginId}^_^${this.requestId}^_^${this.url}^_^${this.width}^_^${this.height}^_^${this.scale}`
  }
}
