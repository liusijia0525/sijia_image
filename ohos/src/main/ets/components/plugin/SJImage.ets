
/** Compatibility state for images created directly outside a Flutter plugin. */
export class SJImage {
  public static readonly defaultLifecycle: SJImageLifecycleState = new SJImageLifecycleState()

  public static get isAppInBackground(): boolean {
    return SJImage.defaultLifecycle.isAppInBackground
  }

  public static set isAppInBackground(value: boolean) {
    SJImage.defaultLifecycle.isAppInBackground = value
  }

  public static addBackgroundListener(listener: SJAppBackgroundStateListener): void {
    SJImage.defaultLifecycle.addBackgroundListener(listener)
  }

  public static removeBackgroundListener(listener: SJAppBackgroundStateListener): void {
    SJImage.defaultLifecycle.removeBackgroundListener(listener)
  }
}

/** Foreground state owned by one Flutter plugin/engine. */
export class SJImageLifecycleState {
  private dartBackground: boolean = false
  private dartStateKnown: boolean = false
  private nativeBackground: boolean | null
  private abilityAttached: boolean = true
  private disposed: boolean = false
  private readonly backgroundListeners: Set<SJAppBackgroundStateListener> = new Set()

  constructor(nativeBackground: boolean | null = false) {
    this.nativeBackground = nativeBackground
  }

  public get isAppInBackground(): boolean {
    return this.disposed || !this.abilityAttached || this.nativeBackground === true || this.dartBackground ||
      (this.nativeBackground === null && !this.dartStateKnown)
  }

  public set isAppInBackground(value: boolean) {
    if (this.disposed) {
      return
    }
    const previous = this.isAppInBackground
    this.dartBackground = value
    this.dartStateKnown = true
    this.notifyIfChanged(previous)
  }

  public setNativeBackground(value: boolean): void {
    if (this.disposed) {
      return
    }
    const previous = this.isAppInBackground
    this.nativeBackground = value
    this.notifyIfChanged(previous)
  }

  public setAbilityAttached(value: boolean, nativeBackground?: boolean | null): void {
    if (this.disposed) {
      return
    }
    const previous = this.isAppInBackground
    this.abilityAttached = value
    if (value && nativeBackground !== undefined) {
      // Apply the new Ability's cached state before notifying listeners.
      this.nativeBackground = nativeBackground
    }
    this.notifyIfChanged(previous)
  }

  public addBackgroundListener(listener: SJAppBackgroundStateListener): void {
    if (!this.disposed) {
      this.backgroundListeners.add(listener)
    }
  }

  public removeBackgroundListener(listener: SJAppBackgroundStateListener): void {
    this.backgroundListeners.delete(listener)
  }

  public dispose(): void {
    if (this.disposed) {
      return
    }
    const previous = this.isAppInBackground
    this.disposed = true
    this.notifyIfChanged(previous)
    this.backgroundListeners.clear()
  }

  private notifyIfChanged(previous: boolean): void {
    const current = this.isAppInBackground
    if (previous === current) {
      return
    }
    for (const listener of this.backgroundListeners) {
      listener.onAppBackgroundStateChanged(current)
    }
  }
}

export interface SJAppBackgroundStateListener {
  onAppBackgroundStateChanged(isInBackground: boolean): void
}
