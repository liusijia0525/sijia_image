import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  TextureRegistry,
  AbilityAware,
  AbilityPluginBinding,
} from '@ohos/flutter_ohos'
import { AbilityLifecycleCallback, common, UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import {
  Log,
  SJUniqueKey,
  SJStringUtils,
  SJMethodParser
} from 'sijia_base_kit/src/main/ets/components/utils/SJUniqueKey'
import { SJImageLoader, SJImageRequest, SJImageResponse, SJMultiFrameImage, SJSingleFrameImage } from './loader/SJImageLoader'
import { SJImageBytesManager, SJImageBytes } from './image/bytes/SJImageBytesManager'
import { SJImageTextureManager, SJImageTexture } from './image/texture/SJImageTextureManager'
import { SJImageLifecycleState } from './SJImage'

const TAG: string = 'SJImage'
const TAG1: string = 'SJImagePlugin'

export default class SJImagePlugin implements FlutterPlugin, MethodCallHandler, AbilityAware {
  private readonly pluginId: string = SJUniqueKey.uuid()
  private readonly loadingMap: Map<string, boolean> = new Map
  private channel: MethodChannel | null = null
  private appContext?: common.Context
  private textureRegistry?: TextureRegistry
  private lifecycle: SJImageLifecycleState = new SJImageLifecycleState(null)
  private lifecycleContext: common.ApplicationContext | null = null
  private lifecycleObserver: SJImageAbilityLifecycleObserver | null = null
  private lifecycleCallbackId: number | null = null

  getUniqueClassName(): string {
    return 'SJImagePlugin'
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.lifecycle = new SJImageLifecycleState(null)
    this.lifecycle.setAbilityAttached(false)
    this.appContext = binding.getApplicationContext()
    this.textureRegistry = binding.getTextureRegistry()
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'com.sijia.flutter/ImageMethodChannel')
    this.channel.setMethodCallHandler(this)
    const observer = new SJImageAbilityLifecycleObserver(this.lifecycle)
    this.lifecycleObserver = observer
    try {
      const context = this.appContext.getApplicationContext()
      this.lifecycleCallbackId = context.on('abilityLifecycle', observer.createCallback())
      this.lifecycleContext = context
    } catch (error) {
      Log.e('registerAbilityLifecycle()', String(error), TAG, TAG1)
    }
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.onDetachedFromAbility()
    this.unregisterAbilityLifecycle()
    this.lifecycle.dispose()
    this.appContext = undefined
    this.textureRegistry = undefined
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null)
      this.channel = null
    }
    this.loadingMap.clear()
    SJImageBytesManager.clear(this.pluginId)
    SJImageTextureManager.clear(this.pluginId)
  }

  onAttachedToAbility(binding: AbilityPluginBinding): void {
    this.lifecycleObserver?.attach(binding.getAbility())
  }

  onDetachedFromAbility(): void {
    this.lifecycleObserver?.detach()
  }

  private unregisterAbilityLifecycle(): void {
    const context = this.lifecycleContext
    const callbackId = this.lifecycleCallbackId
    this.lifecycleContext = null
    this.lifecycleCallbackId = null
    this.lifecycleObserver?.dispose()
    this.lifecycleObserver = null
    if (context !== null && callbackId !== null) {
      try {
        context.off('abilityLifecycle', callbackId, (error) => {
          if (error) {
            Log.e('unregisterAbilityLifecycle()', String(error), TAG, TAG1)
          }
        })
      } catch (error) {
        Log.e('unregisterAbilityLifecycle()', String(error), TAG, TAG1)
      }
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    const logRequestId: string = SJMethodParser.getString(call, 'requestId') ?? ''
    Log.d('onMethodCall()', logRequestId.length > 0 ? `${call.method}, requestId=${logRequestId}` : call.method,
      TAG, TAG1)
    if (call.method === 'getPlatformVersion') {
      result.success('OpenHarmony ^ ^ ')
    } else if (call.method === 'preload') {
      const requestId: string = SJMethodParser.getString(call, 'requestId') ?? ''
      const url: string = SJMethodParser.getString(call, 'url') ?? ''
      const width: number = SJMethodParser.getInt(call, 'width') ?? 0
      const height: number = SJMethodParser.getInt(call, 'height') ?? 0
      const scale: number = SJMethodParser.getFloat(call, 'scale') ?? 1.0
      const flutterPackageName: string = SJMethodParser.getString(call, 'package') ?? ''
      const request = new SJImageRequest(this.pluginId, requestId, url, width, height, scale, flutterPackageName)
      if (SJStringUtils.isEmpty(requestId)) {
        result.success(false)
        return
      }

      if (SJImageLoader.loadImageDelegate === null) {
        result.success(false)
        return
      }
      let completed = false
      SJImageLoader.loadImageDelegate.load(request, (response: SJImageResponse) => {
        if (completed) {
          return
        }
        completed = true
        const ok = SJStringUtils.isEmpty(response.error)
        this.disposeResponse(response)
        result.success(ok)
      })
    } else if (call.method === 'getImageLocalPath') {
      const requestId: string = SJMethodParser.getString(call, 'requestId') ?? ''
      const url: string = SJMethodParser.getString(call, 'url') ?? ''
      const width: number = SJMethodParser.getInt(call, 'width') ?? 0
      const height: number = SJMethodParser.getInt(call, 'height') ?? 0
      const scale: number = SJMethodParser.getFloat(call, 'scale') ?? 1.0
      const flutterPackageName: string = SJMethodParser.getString(call, 'package') ?? ''
      const request = new SJImageRequest(this.pluginId, requestId, url, width, height, scale, flutterPackageName)
      if (SJStringUtils.isEmpty(requestId)) {
        this.onError('requestId is null.', request, result)
        return
      }
      if (SJImageLoader.getImageLocalPathDelegate === null) {
        this.onError('SJImageLoader.getImageLocalPathDelegate is null', request, result)
        return
      }
      let completed = false
      SJImageLoader.getImageLocalPathDelegate.getImageLocalPath(request, (error: string, path: string) => {
        if (completed) {
          return
        }
        completed = true
        const info: Map<Object, Object> = new Map()
        if (SJStringUtils.isNotEmpty(error)) {
          info.set('error', error)
        } else {
          info.set('path', path)
        }
        Log.d('getImageLocalPath() result',
          SJStringUtils.isNotEmpty(error) ? `requestId=${request.requestId}, error=${error}` :
            `requestId=${request.requestId}, path=${path}`,
          TAG, TAG1)
        result.success(info)
      })
    } else if (call.method === 'requestImageTexture' || call.method === 'requestImageBytes') {
      if (this.lifecycle.isAppInBackground) {
        const info: Map<Object, Object> = new Map()
        info.set('error', 'app is in background.')
        result.success(info)
        return
      }

      const requestId: string = SJMethodParser.getString(call, 'requestId') ?? ''
      const url: string = SJMethodParser.getString(call, 'url') ?? ''
      const width: number = SJMethodParser.getInt(call, 'width') ?? 0
      const height: number = SJMethodParser.getInt(call, 'height') ?? 0
      const scale: number = SJMethodParser.getFloat(call, 'scale') ?? 1.0
      const flutterPackageName: string = SJMethodParser.getString(call, 'package') ?? ''
      const request = new SJImageRequest(this.pluginId, requestId, url, width, height, scale, flutterPackageName)
      if (SJStringUtils.isEmpty(requestId)) {
        this.onError('requestId is null.', request, result)
        return
      }

      if (SJImageLoader.loadImageDelegate === null) {
        this.onError('SJImageLoader.loadImageDelegate is null', request, result)
        return
      }
      this.loadingMap.set(requestId, true)
      let completed = false
      SJImageLoader.loadImageDelegate.load(request, (response: SJImageResponse) => {
        if (completed) {
          return
        }
        completed = true
        const ok = this.loadingMap.get(requestId)
        this.loadingMap.delete(requestId)
        if (this.lifecycle.isAppInBackground) {
          this.disposeResponse(response)
          this.onError('app is in background.', request, result)
          return
        }
        if (!ok || this.textureRegistry === undefined) {
          this.disposeResponse(response)
          this.onError('requestId is invalid.', request, result)
          return
        }

        if (SJStringUtils.isNotEmpty(response.error)) {
          this.disposeResponse(response)
          this.onError(response.error, response.request, result)
        } else if (response.multiFrameImage != null) {
          if (call.method === 'requestImageTexture') {
            this.onMultiFrameTexture(response.multiFrameImage, request, result)
          } else if (call.method === 'requestImageBytes') {
            this.onMultiFrameBytes(response.multiFrameImage, request, result)
          }
        } else if (response.singleFrameImage != null) {
          if (call.method === 'requestImageTexture') {
            this.onSingleFrameTexture(response.singleFrameImage, request, result)
          } else if (call.method === 'requestImageBytes') {
            this.onSingleFrameBytes(response.singleFrameImage, request, result)
          }
        } else {
          this.onError('SJImageLoader returned no image.', request, result)
        }
      })
    } else if (call.method === 'releaseImageTexture' || call.method === 'releaseImageBytes') {
      const requestId: string = SJMethodParser.getString(call, 'requestId') ?? ''
      const url: string = SJMethodParser.getString(call, 'url') ?? ''
      const width: number = SJMethodParser.getInt(call, 'width') ?? 0
      const height: number = SJMethodParser.getInt(call, 'height') ?? 0
      const scale: number = SJMethodParser.getFloat(call, 'scale') ?? 1.0
      const flutterPackageName: string = SJMethodParser.getString(call, 'package') ?? ''
      const request = new SJImageRequest(this.pluginId, requestId, url, width, height, scale, flutterPackageName)
      if (SJStringUtils.isEmpty(requestId)) {
        this.onError('requestId is null.', request, result)
        return
      }

      this.loadingMap.delete(requestId)
      if (call.method === 'releaseImageTexture') {
        SJImageTextureManager.remove(request)
      }
      if (call.method === 'releaseImageBytes') {
        SJImageBytesManager.remove(request)
      }

      const info: Map<Object, Object> = new Map()
      info.set('success', true)
      result.success(info)
    } else if (call.method === 'setAppInBackground') {
      const isAppInBackground: boolean = SJMethodParser.getBoolean(call, 'isAppInBackground') ?? false
      this.lifecycle.isAppInBackground = isAppInBackground
      result.success(true)
    } else {
      result.notImplemented()
    }
  }

  private disposeResponse(response: SJImageResponse): void {
    response.multiFrameImage?.dispose()
    response.singleFrameImage?.dispose()
  }

  private onError(error: string, request: SJImageRequest, result: MethodResult): void {
    const info: Map<Object, Object> = new Map()
    info.set('error', error)
    info.set('requestId', request.requestId)
    info.set('requestUrl', request.url)
    result.success(info)
  }

  private async onMultiFrameTexture(multiFrameImage: SJMultiFrameImage, imageRequest: SJImageRequest,
    result: MethodResult): Promise<void> {
    if (multiFrameImage === undefined || multiFrameImage === null) {
      this.onError('onMultiFrameTexture(), multiFrameImage is null', imageRequest, result)
      return
    }
    if (this.textureRegistry === undefined) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameTexture(), textureRegistry is null', imageRequest, result)
      return
    }
    if (multiFrameImage.list === undefined || multiFrameImage.list === null) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameTexture(), multiFrameImage.list is null', imageRequest, result)
      return
    }
    if (multiFrameImage.delayTimeList === undefined || multiFrameImage.delayTimeList === null) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameTexture(), multiFrameImage.delayTimeList is null', imageRequest, result)
      return
    }
    try {
      const imageTexture: SJImageTexture = new SJImageTexture(
        multiFrameImage,
        this.textureRegistry,
        imageRequest.scale,
        imageRequest.width,
        imageRequest.height,
        this.lifecycle,
      )
      SJImageTextureManager.put(imageRequest, imageTexture)

      result.success(imageTexture.toMap())
    } catch (e) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameTexture(), e=' + e, imageRequest, result)
    }
  }

  private async onSingleFrameTexture(singleFrameImage: SJSingleFrameImage, imageRequest: SJImageRequest,
    result: MethodResult): Promise<void> {
    if (singleFrameImage === undefined || singleFrameImage === null) {
      this.onError('onSingleFrameTexture(), singleFrameImage is null', imageRequest, result)
      return
    }
    if (this.textureRegistry === undefined) {
      singleFrameImage.dispose()
      this.onError('onSingleFrameTexture(), textureRegistry is null', imageRequest, result)
      return
    }
    if (singleFrameImage.bitmap === undefined || singleFrameImage.bitmap === null) {
      singleFrameImage.dispose()
      this.onError('onSingleFrameTexture(), singleFrameImage.bitmap is null', imageRequest, result)
      return
    }
    try {
      const imageTexture: SJImageTexture = new SJImageTexture(
        singleFrameImage,
        this.textureRegistry,
        imageRequest.scale,
        imageRequest.width,
        imageRequest.height,
        this.lifecycle,
      )
      SJImageTextureManager.put(imageRequest, imageTexture)

      result.success(imageTexture.toMap())
    } catch (e) {
      singleFrameImage.dispose()
      this.onError('onSingleFrameTexture(), e=' + e, imageRequest, result)
    }
  }

  private async onMultiFrameBytes(multiFrameImage: SJMultiFrameImage, imageRequest: SJImageRequest,
    result: MethodResult): Promise<void> {
    if (multiFrameImage === undefined || multiFrameImage === null) {
      this.onError('onMultiFrameBytes(), multiFrameImage is null', imageRequest, result)
      return
    }
    if (multiFrameImage.list === undefined || multiFrameImage.list === null) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameBytes(), multiFrameImage.list is null', imageRequest, result)
      return
    }
    if (multiFrameImage.delayTimeList === undefined || multiFrameImage.delayTimeList === null) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameBytes(), multiFrameImage.delayTimeList is null', imageRequest, result)
      return
    }
    try {
      const imageBytes: SJImageBytes = new SJImageBytes(multiFrameImage)
      SJImageBytesManager.put(imageRequest, imageBytes)

      result.success(imageBytes.toMap())
    } catch (e) {
      multiFrameImage.dispose()
      this.onError('onMultiFrameBytes(), e=' + e, imageRequest, result)
    }
  }

  private async onSingleFrameBytes(singleFrameImage: SJSingleFrameImage, imageRequest: SJImageRequest,
    result: MethodResult): Promise<void> {
    if (singleFrameImage === undefined || singleFrameImage === null) {
      this.onError('onSingleFrameBytes(), singleFrameImage is null', imageRequest, result)
      return
    }
    if (singleFrameImage.bitmap === undefined || singleFrameImage.bitmap === null) {
      singleFrameImage.dispose()
      this.onError('onSingleFrameBytes(), singleFrameImage.bitmap is null', imageRequest, result)
      return
    }
    try {
      const imageBytes: SJImageBytes = new SJImageBytes(singleFrameImage)
      SJImageBytesManager.put(imageRequest, imageBytes)

      result.success(imageBytes.toMap())
    } catch (e) {
      singleFrameImage.dispose()
      this.onError('onSingleFrameBytes(), e=' + e, imageRequest, result)
    }
  }
}

/** Filters process-wide callbacks to the UIAbility associated with this engine. */
class SJImageAbilityLifecycleObserver {
  private ability: UIAbility | null = null
  private abilityBackgroundStates: WeakMap<UIAbility, boolean> = new WeakMap()
  private disposed: boolean = false
  private readonly lifecycle: SJImageLifecycleState

  constructor(lifecycle: SJImageLifecycleState) {
    this.lifecycle = lifecycle
  }

  createCallback(): AbilityLifecycleCallback {
    return {
      onAbilityCreate: (_ability: UIAbility): void => {
      },
      onAbilityContinue: (_ability: UIAbility): void => {
      },
      onAbilityDestroy: (ability: UIAbility): void => this.onAbilityDestroy(ability),
      onAbilityForeground: (ability: UIAbility): void => this.onAbilityForeground(ability),
      onAbilityBackground: (ability: UIAbility): void => this.onAbilityBackground(ability),
      onWindowStageCreate: (_ability: UIAbility, _stage: window.WindowStage): void => {
      },
      onWindowStageDestroy: (_ability: UIAbility, _stage: window.WindowStage): void => {
      },
      onWindowStageActive: (_ability: UIAbility, _stage: window.WindowStage): void => {
      },
      onWindowStageInactive: (_ability: UIAbility, _stage: window.WindowStage): void => {
      },
    }
  }

  attach(ability: UIAbility): void {
    if (this.disposed || ability === this.ability) {
      return
    }
    this.ability = ability
    const background = this.abilityBackgroundStates.get(ability)
    this.lifecycle.setAbilityAttached(true, background === undefined ? null : background)
  }

  detach(): void {
    if (this.disposed) {
      return
    }
    this.ability = null
    this.lifecycle.setAbilityAttached(false)
  }

  dispose(): void {
    if (this.disposed) {
      return
    }
    this.detach()
    this.disposed = true
    this.abilityBackgroundStates = new WeakMap()
  }

  onAbilityForeground(ability: UIAbility): void {
    if (this.disposed) {
      return
    }
    this.abilityBackgroundStates.set(ability, false)
    if (ability === this.ability) {
      this.lifecycle.setNativeBackground(false)
    }
  }

  onAbilityBackground(ability: UIAbility): void {
    if (this.disposed) {
      return
    }
    this.abilityBackgroundStates.set(ability, true)
    if (ability === this.ability) {
      this.lifecycle.setNativeBackground(true)
    }
  }

  onAbilityDestroy(ability: UIAbility): void {
    if (this.disposed) {
      return
    }
    this.abilityBackgroundStates.delete(ability)
    if (ability === this.ability) {
      this.detach()
    }
  }
}
