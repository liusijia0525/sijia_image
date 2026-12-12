import { common, UIAbility } from '@kit.AbilityKit'
import { hilog, hidebug } from '@kit.PerformanceAnalysisKit'
import fs from '@ohos.file.fs'
import util from '@ohos.util'
import { FlutterEngine, FlutterEngineGroup, FlutterAbility, FlutterView, MethodChannel, MethodCall, MethodResult, MethodCallHandler } from '@ohos/flutter_ohos'
import { Options } from '@ohos/flutter_ohos/src/main/ets/embedding/engine/FlutterEngineGroup'
import { DartEntrypoint } from '@ohos/flutter_ohos/src/main/ets/embedding/engine/dart/DartExecutor'
import { EngineLifecycleListener } from '@ohos/flutter_ohos/src/main/ets/embedding/engine/FlutterEngine'
import { SJMapParser, SJMethodParser } from 'sijia_base_kit/src/main/ets/components/utils/SJUniqueKey'

export interface DeepTestProbe {
  snapshot(): Map<string, Object>
  onMethodCall(call: MethodCall, result: MethodResult, engine: FlutterEngine): boolean
}
export interface DeepEngineConfigurer { configure(engine: FlutterEngine): void }
class PluginRecord {
  name: string
  reference: WeakRef<Object>
  constructor(name: string, plugin: Object) { this.name = name; this.reference = new WeakRef(plugin) }
}
class EngineRecord {
  id: string
  engine: WeakRef<FlutterEngine>
  plugins: Array<PluginRecord> = []
  destroyCount: number = 0
  constructor(id: string, engine: FlutterEngine) {
    this.id = id; this.engine = new WeakRef(engine)
    for (const name of ['SJFlutterPluginRegister', 'SJImagePlugin', 'SJInvokePlugin']) {
      const registry = engine.getPlugins()
      if (registry !== null && registry.has(name)) this.plugins.push(new PluginRecord(name, registry.get(name)))
    }
  }
}
class EngineObserver implements EngineLifecycleListener {
  private record: EngineRecord
  private host: DeepTestHost
  constructor(record: EngineRecord, host: DeepTestHost) { this.record = record; this.host = host }
  onPreEngineRestart(): void { this.host.event('engine.restart', new Map<string, Object>([['engineId', this.record.id]])) }
  onEngineWillDestroy(): void {
    this.record.destroyCount++
    this.host.event('engine.destroy', new Map<string, Object>([['engineId', this.record.id], ['count', this.record.destroyCount]]))
  }
}
class HostHandler implements MethodCallHandler {
  private host: DeepTestHost
  private record: EngineRecord
  constructor(host: DeepTestHost, record: EngineRecord) { this.host = host; this.record = record }
  onMethodCall(call: MethodCall, result: MethodResult): void { this.host.handle(this.record, call, result) }
}
class BackgroundRequest {
  result: MethodResult
  backgroundSeen: boolean = false
  backgroundBefore: number
  foregroundBefore: number
  timer: number = -1
  constructor(result: MethodResult, background: number, foreground: number) { this.result = result; this.backgroundBefore = background; this.foregroundBefore = foreground }
}

/** 示例诊断专用：宿主、引擎和插件历史只通过 WeakRef 观测。 */
export class DeepTestHost {
  private static instance: DeepTestHost | null = null
  static shared(context?: common.Context): DeepTestHost {
    if (DeepTestHost.instance === null) {
      if (!context) throw new Error('DeepTestHost first call requires context')
      DeepTestHost.instance = new DeepTestHost(context.getApplicationContext())
    }
    return DeepTestHost.instance
  }
  private context: common.Context
  private readonly packageName: string = 'sijia_image'
  private readonly sessionId: string = util.generateRandomUUID()
  private readonly directory: string
  private records: Array<EngineRecord> = []
  private views: Array<WeakRef<FlutterView>> = []
  private ability: WeakRef<FlutterAbility> | null = null
  private probe: DeepTestProbe | null = null
  private configurer: DeepEngineConfigurer | null = null
  private children: Map<string, FlutterEngine> = new Map()
  private group: FlutterEngineGroup = new FlutterEngineGroup()
  private nextEngine: number = 0
  private reportCount: number = 0
  private heapCount: number = 0
  private gcCount: number = 0
  private eventCount: number = 0
  private backgrounds: number = 0
  private foregrounds: number = 0
  private pendingBackground: BackgroundRequest | null = null
  private teardownCapture: boolean = false
  private constructor(context: common.Context) {
    this.context = context
    this.directory = `${context.filesDir}/deep-tests/${this.packageName}/${this.sessionId}`
    fs.mkdirSync(this.directory, true)
    this.event('session', new Map<string, Object>([['directory', this.directory], ['filesDir', context.filesDir]]))
  }
  attachRoot(engine: FlutterEngine, ability: FlutterAbility, probe: DeepTestProbe, configurer: DeepEngineConfigurer): void {
    this.ability = new WeakRef(ability)
    this.probe = probe
    this.configurer = configurer
    this.attach(engine, 'root')
  }
  trackView(view: FlutterView | null): void { if (view) this.views.push(new WeakRef(view)) }
  private attach(engine: FlutterEngine, id: string): void {
    const record = new EngineRecord(id, engine)
    this.records.push(record)
    engine.addEngineLifecycleListener(new EngineObserver(record, this))
    new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), 'sj_deep_test/host').setMethodCallHandler(new HostHandler(this, record))
    this.event('engine.create', new Map<string, Object>([['engineId', id], ['nativePointer', String(engine.getFlutterNapi().nativeShellHolderId)]]))
  }
  lifecycle(state: string): void {
    if (state === 'background') {
      this.backgrounds++
      if (this.pendingBackground) this.pendingBackground.backgroundSeen = true
    } else if (state === 'foreground') {
      this.foregrounds++
      const pending = this.pendingBackground
      if (pending && pending.backgroundSeen) {
        this.pendingBackground = null
        clearTimeout(pending.timer)
        setTimeout(() => pending.result.success(new Map<string, Object>([
          ['backgrounds', this.backgrounds - pending.backgroundBefore], ['foregrounds', this.foregrounds - pending.foregroundBefore]
        ])), 80)
      }
    }
    this.event(`ability.${state}`, new Map<string, Object>())
    if (state === 'destroy' && this.teardownCapture) {
      setTimeout(() => {
        try {
          const name = `sj-deep-${this.packageName}-teardown`
          hidebug.dumpJsHeapData(name)
          const path = `${this.context.filesDir}/${name}.heapsnapshot`
          this.write(`${this.directory}/teardown-state.json`, JSON.stringify(SJMapParser.toRecord(this.snapshot())))
          this.event('teardown.heap', new Map<string, Object>([['path', path], ['sizeBytes', fs.statSync(path).size]]))
        } catch (error) { this.event('teardown.error', new Map<string, Object>([['error', String(error)]])) }
      }, 1800)
    }
  }
  runAgain(): void {
    const engine = this.records.find((record: EngineRecord) => record.id === 'root')?.engine.deref()
    if (engine) new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), 'sj_deep_test/host').invokeMethod('runAll', null)
  }
  event(name: string, fields: Map<string, Object>): void {
    const map = new Map<string, Object>([['package', this.packageName], ['sessionId', this.sessionId], ['event', name], ['time', Date.now()], ['sequence', ++this.eventCount]])
    fields.forEach((value: Object, key: string) => map.set(key, value))
    const line = JSON.stringify(SJMapParser.toRecord(map))
    this.write(`${this.directory}/native-events.jsonl`, line + '\n', true)
    hilog.info(0x0000, 'SJDeepHost', '%{public}s', line)
  }
  private write(path: string, content: string, append: boolean = false): void {
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | (append ? fs.OpenMode.APPEND : fs.OpenMode.TRUNC))
    try { fs.writeSync(file.fd, content) } finally { fs.closeSync(file) }
  }
  snapshot(): Map<string, Object> {
    const engines: Array<Map<string, Object>> = []
    const alive: Array<string> = []
    const active: Array<string> = []
    const plugins: Array<Map<string, Object>> = []
    let destroyed = 0
    for (const record of this.records) {
      const engine = record.engine.deref()
      const attached = engine ? engine.getFlutterNapi().isAttached() : false
      if (engine) alive.push(record.id)
      if (engine && attached && record.destroyCount === 0) active.push(record.id)
      if (record.destroyCount > 0) destroyed++
      engines.push(new Map<string, Object>([['engineId', record.id], ['id', record.id], ['alive', engine !== undefined], ['attached', attached], ['destroyCount', record.destroyCount]]))
      for (const plugin of record.plugins) plugins.push(new Map<string, Object>([['engineId', record.id], ['name', plugin.name], ['alive', plugin.reference.deref() !== undefined]]))
    }
    return new Map<string, Object>([
      ['package', this.packageName], ['sessionId', this.sessionId], ['engineCreated', this.records.length], ['engineDestroyed', destroyed],
      ['engineAliveIds', alive], ['engineIds', active], ['engines', engines], ['pluginRefs', plugins],
      ['viewAliveCount', this.views.filter((view: WeakRef<FlutterView>) => view.deref() !== undefined).length],
      ['abilityAlive', this.ability?.deref() !== undefined], ['managedChildren', this.children.size],
      ['backgrounds', this.backgrounds], ['foregrounds', this.foregrounds],
      ['packageState', this.probe?.snapshot() ?? new Map<string, Object>()], ['pssKb', Number(hidebug.getPss())],
      ['nativeAllocatedBytes', Number(hidebug.getNativeHeapAllocatedSize())]
    ])
  }
  handle(record: EngineRecord, call: MethodCall, result: MethodResult): void {
    try {
      const engine = record.engine.deref()
      if (!engine) { result.error('deep_test_engine_gone', record.id, null); return }
      if (call.method === 'bootstrap') {
        result.success(new Map<string, Object>([
          ['package', this.packageName], ['sessionId', this.sessionId], ['engineId', record.id], ['isChild', record.id !== 'root'],
          ['filesDir', this.context.filesDir], ['reportDirectory', this.directory], ['httpBaseUrl', 'http://127.0.0.1:18765']
        ]))
      } else if (call.method === 'snapshot' || call.method === 'checkpoint') result.success(this.snapshot())
      else if (call.method === 'recordEvent') {
        this.write(`${this.directory}/events.jsonl`, JSON.stringify(SJMapParser.toRecord(SJMethodParser.args(call))) + '\n', true)
        result.success(null)
      } else if (call.method === 'finish') {
        const path = `${this.directory}/report-${++this.reportCount}.json`
        this.write(path, JSON.stringify(SJMapParser.toRecord(SJMethodParser.args(call))))
        this.event('report', new Map<string, Object>([['path', path]]))
        result.success(new Map<string, Object>([['reportPath', path]]))
      } else if (call.method === 'collect' || call.method === 'forceGc') {
        this.event('gc.request', new Map<string, Object>([['gcSequence', ++this.gcCount]]))
        setTimeout(() => result.success(this.snapshot()), 750)
      } else if (call.method === 'backgroundRoundTrip') {
        if (this.pendingBackground) { result.error('deep_test_background_pending', 'Only one background request at a time.', null); return }
        const pending = new BackgroundRequest(result, this.backgrounds, this.foregrounds)
        pending.timer = setTimeout(() => {
          if (this.pendingBackground === pending) { this.pendingBackground = null; pending.result.error('deep_test_background_timeout', 'No actual background/resume cycle observed.', null) }
        }, 18000)
        this.pendingBackground = pending
        this.event('background.request', new Map<string, Object>([['holdMillis', SJMethodParser.getInt(call, 'holdMillis') ?? 1600]]))
      } else if (call.method === 'heapSnapshot') {
        const name = `sj-deep-${this.packageName}-${++this.heapCount}`
        hidebug.dumpJsHeapData(name)
        const path = `${this.context.filesDir}/${name}.heapsnapshot`
        result.success(new Map<string, Object>([['path', path], ['sizeBytes', fs.statSync(path).size], ['snapshot', this.snapshot()]]))
      } else if (call.method === 'createEngine') {
        if (!this.configurer) throw new Error('Missing child engine configurer')
        const entrypoint = DartEntrypoint.createDefault()
        entrypoint.dartEntrypointFunctionName = 'deepChildMain'
        const id = `child-${++this.nextEngine}`
        const child = this.group.createAndRunEngineByOptions(new Options(this.context).setDartEntrypoint(entrypoint).setInitialRoute(id))
        this.configurer.configure(child)
        this.children.set(id, child)
        this.attach(child, id)
        result.success(new Map<string, Object>([['engineId', id]]))
      } else if (call.method === 'destroyEngine') {
        const id = SJMethodParser.getString(call, 'engineId') ?? ''
        const child = this.children.get(id)
        if (!child) { result.error('deep_test_unknown_engine', id, null); return }
        this.children.delete(id)
        result.success(true)
        setTimeout(() => child.destroy(), 0)
      } else if (call.method === 'detachPlugins') {
        if (this.children.size > 0) { result.error('deep_test_children_alive', 'Destroy children before plugin detach.', null); return }
        const registry = engine.getPlugins()
        if (registry === null) { result.error('deep_test_registry_unavailable', 'Engine plugin registry is unavailable.', null); return }
        const removed: Array<string> = []
        for (const name of ['SJImagePlugin', 'SJInvokePlugin', 'SJFlutterPluginRegister']) {
          if (registry.has(name)) { registry.remove(name); removed.push(name) }
        }
        this.event('plugins.detached', new Map<string, Object>([['engineId', record.id], ['removed', removed]]))
        result.success(new Map<string, Object>([['removed', removed], ['engineRetainedForDiagnostics', true]]))
      } else if (call.method === 'closeRootAndSnapshot') {
        if (this.children.size > 0) { result.error('deep_test_children_alive', 'Destroy child engines before root teardown.', null); return }
        this.teardownCapture = true
        const path = `${this.context.filesDir}/sj-deep-${this.packageName}-teardown.heapsnapshot`
        result.success(new Map<string, Object>([['path', path], ['statePath', `${this.directory}/teardown-state.json`]]))
        const weak = this.ability
        setTimeout(() => weak?.deref()?.context.terminateSelf(), 250)
      } else if (!(this.probe?.onMethodCall(call, result, engine) ?? false)) result.notImplemented()
    } catch (error) {
      this.event('host.error', new Map<string, Object>([['method', call.method], ['error', String(error)]]))
      result.error('deep_test_host_error', String(error), null)
    }
  }
}
