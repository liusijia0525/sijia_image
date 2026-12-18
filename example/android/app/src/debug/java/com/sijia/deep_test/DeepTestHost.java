package com.sijia.deep_test;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.Application;
import android.content.Context;
import android.os.Bundle;
import android.os.Debug;
import android.os.Handler;
import android.os.Looper;
import android.os.Process;
import android.util.Log;
import org.json.JSONObject;
import java.io.File;
import java.io.FileWriter;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import io.flutter.FlutterInjector;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.FlutterEngineGroup;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Example diagnostics only: previous engine/plugin/Activity observations are weak. */
public final class DeepTestHost implements Application.ActivityLifecycleCallbacks {
  public interface Probe {
    Map<String,Object> snapshot();
    boolean onMethodCall(MethodCall call, MethodChannel.Result result, FlutterEngine engine);
  }
  public interface Configurer { void configure(FlutterEngine engine); }
  private static DeepTestHost instance;
  private final Context context;
  private final Handler main = new Handler(Looper.getMainLooper());
  private final String packageName;
  private final String sessionId = UUID.randomUUID().toString();
  private final File directory;
  private final List<EngineRecord> records = new ArrayList<>();
  private final Map<String,FlutterEngine> children = new LinkedHashMap<>();
  private WeakReference<Activity> activity = new WeakReference<>(null);
  private Probe probe;
  private Configurer configurer;
  private FlutterEngineGroup group;
  private int nextChild, eventCount, reportCount, heapCount, backgrounds, foregrounds;
  private MethodChannel.Result backgroundResult;
  private int backgroundBefore, foregroundBefore;
  private static final String[] PLUGINS = {
    "com.sijia.flutter.sijia_image.SJImagePlugin",
    "com.sijia.flutter.sijia_invoke.SJInvokePlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.log.SJLogPlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.cache.SJCachePlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.crash.SJCrashPlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.network.SJNetworkPlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.notification.SJNotificationPlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.file_path.SJFilePathPlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.file_storage.SJFileStoragePlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.platform_info.SJPlatformInfoPlugin",
    "com.sijia.flutter.sijia_base_kit.plugin.air_transfer.SJAirTransferPlugin"
  };
  private static final class PluginRecord {
    final String name;
    final WeakReference<FlutterPlugin> reference;
    PluginRecord(FlutterPlugin plugin) { name=plugin.getClass().getSimpleName(); reference=new WeakReference<>(plugin); }
  }
  private static final class EngineRecord {
    final String id;
    final WeakReference<FlutterEngine> engine;
    final List<PluginRecord> plugins = new ArrayList<>();
    int destroyCount;
    EngineRecord(String id, FlutterEngine engine) {
      this.id=id; this.engine=new WeakReference<>(engine);
      for(String name:PLUGINS) {
        Class<? extends FlutterPlugin> type=pluginType(name);
        if(type!=null && engine.getPlugins().has(type)) plugins.add(new PluginRecord(engine.getPlugins().get(type)));
      }
    }
  }
  @SuppressWarnings("unchecked")
  private static Class<? extends FlutterPlugin> pluginType(String name) {
    try { return (Class<? extends FlutterPlugin>) Class.forName(name).asSubclass(FlutterPlugin.class); }
    catch(ClassNotFoundException ignored) { return null; }
  }
  private DeepTestHost(Context context) {
    this.context=context.getApplicationContext();
    packageName=this.context.getPackageName().contains("base_kit")?"sijia_base_kit":this.context.getPackageName().contains("invoke")?"sijia_invoke":"sijia_image";
    directory=new File(this.context.getFilesDir(),"deep-tests/"+packageName+"/"+sessionId);
    if(!directory.mkdirs() && !directory.isDirectory()) throw new IllegalStateException("Cannot create diagnostic directory");
    ((Application)this.context).registerActivityLifecycleCallbacks(this);
  }
  public static DeepTestHost shared() {
    if(instance==null) throw new IllegalStateException("DeepTestHost is not installed");
    return instance;
  }
  public static void attachRoot(Activity activity, FlutterEngine engine, Probe probe, Configurer configurer) {
    if(instance==null) instance=new DeepTestHost(activity);
    instance.activity=new WeakReference<>(activity); instance.probe=probe; instance.configurer=configurer;
    instance.attach(engine,"root");
    instance.event("session",map("sessionId",instance.sessionId,"directory",instance.directory.getAbsolutePath(),"pid",Process.myPid()));
  }
  private void attach(FlutterEngine engine, String id) {
    EngineRecord record=new EngineRecord(id,engine);records.add(record);
    engine.addEngineLifecycleListener(new FlutterEngine.EngineLifecycleListener() {
      @Override public void onPreEngineRestart() { event("engine.restart",map("engineId",record.id)); }
      @Override public void onEngineWillDestroy() { record.destroyCount++;event("engine.destroy",map("engineId",record.id,"count",record.destroyCount)); }
    });
    new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"sj_deep_test/host")
      .setMethodCallHandler((call,result)->handle(record,call,result));
    event("engine.create",map("engineId",id,"identity",System.identityHashCode(engine)));
  }
  public void runAgain() {
    for(EngineRecord record:records) if(record.id.equals("root")) {
      FlutterEngine engine=record.engine.get();
      if(engine!=null) new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"sj_deep_test/host").invokeMethod("runAll",null);
      return;
    }
  }
  public Map<String,Object> snapshot() {
    List<Object> engines=new ArrayList<>(),plugins=new ArrayList<>();List<String> alive=new ArrayList<>(),active=new ArrayList<>();int destroyed=0;
    for(EngineRecord record:records) {
      FlutterEngine engine=record.engine.get();boolean attached=engine!=null && engine.getDartExecutor().isExecutingDart() && record.destroyCount==0;
      if(engine!=null) alive.add(record.id); if(attached) active.add(record.id); if(record.destroyCount>0) destroyed++;
      engines.add(map("engineId",record.id,"id",record.id,"alive",engine!=null,"attached",attached,"destroyCount",record.destroyCount));
      for(PluginRecord plugin:record.plugins) plugins.add(map("engineId",record.id,"name",plugin.name,"alive",plugin.reference.get()!=null));
    }
    return map("package",packageName,"sessionId",sessionId,"engineCreated",records.size(),"engineDestroyed",destroyed,
      "engineAliveIds",alive,"engineIds",active,"engines",engines,"pluginRefs",plugins,"abilityAlive",activity.get()!=null,
      "activityAlive",activity.get()!=null,"managedChildren",children.size(),"backgrounds",backgrounds,"foregrounds",foregrounds,
      "packageState",probe==null?map():probe.snapshot(),"pssKb",Debug.getPss(),"nativeAllocatedBytes",Debug.getNativeHeapAllocatedSize());
  }
  private void handle(EngineRecord record, MethodCall call, MethodChannel.Result result) {
    try {
      FlutterEngine engine=record.engine.get();if(engine==null) {result.error("deep_engine_gone",record.id,null);return;}
      Map<?,?> args=call.arguments instanceof Map?(Map<?,?>)call.arguments:new LinkedHashMap<>();
      switch(call.method) {
        case "bootstrap": result.success(map("package",packageName,"sessionId",sessionId,"engineId",record.id,"isChild",!record.id.equals("root"),
          "filesDir",context.getFilesDir().getAbsolutePath(),"reportDirectory",directory.getAbsolutePath(),"httpBaseUrl","http://127.0.0.1:18765"));return;
        case "snapshot":case "checkpoint":result.success(snapshot());return;
        case "recordEvent":write(new File(directory,"events.jsonl"),new JSONObject((Map)call.arguments).toString()+"\n",true);result.success(null);return;
        case "finish":File report=new File(directory,"report-"+(++reportCount)+".json");write(report,new JSONObject((Map)call.arguments).toString(),false);
          event("report",map("path",report.getAbsolutePath()));result.success(map("reportPath",report.getAbsolutePath()));return;
        case "collect":case "forceGc":event("gc.request",map("gcSequence",eventCount));System.gc();System.runFinalization();
          main.postDelayed(()->result.success(snapshot()),750);return;
        case "backgroundRoundTrip":
          if(backgroundResult!=null) {result.error("deep_background_pending","One request at a time",null);return;}
          backgroundResult=result;backgroundBefore=backgrounds;foregroundBefore=foregrounds;
          long holdMillis=args.get("holdMillis") instanceof Number?((Number)args.get("holdMillis")).longValue():1600L;
          event("background.request",map("holdMillis",holdMillis));
          Activity bgOwner=activity.get();
          if(bgOwner!=null) {
            boolean movedToBack=bgOwner.moveTaskToBack(true);
            event("background.sentToBack",map("taskId",bgOwner.getTaskId(),"movedToBack",movedToBack));
            main.postDelayed(()->{
              Activity current=activity.get();
              if(current!=null) {
                try {
                  ActivityManager manager=(ActivityManager)current.getSystemService(Context.ACTIVITY_SERVICE);
                  boolean moved=false;
                  for(ActivityManager.AppTask task:manager.getAppTasks()) {
                    if(task.getTaskInfo().id==current.getTaskId()) { task.moveToFront(); moved=true; break; }
                  }
                  event("background.resume.requested",map("taskId",current.getTaskId(),"taskMovedToFront",moved));
                } catch(Throwable error) {
                  event("background.resume.error",map("error",error.toString()));
                }
              }
            },holdMillis);
          }
          main.postDelayed(()->{if(backgroundResult==result){backgroundResult=null;result.error("deep_background_timeout","Actual background/resume not observed",null);}},18000);return;
        case "createEngine":
          if(group==null) group=new FlutterEngineGroup(context);
          String id="child-"+(++nextChild);
          DartExecutor.DartEntrypoint entry=new DartExecutor.DartEntrypoint(FlutterInjector.instance().flutterLoader().findAppBundlePath(),"deepChildMain");
          FlutterEngine child=group.createAndRunEngine(new FlutterEngineGroup.Options(context).setDartEntrypoint(entry).setInitialRoute(id));
          if(configurer!=null) configurer.configure(child);children.put(id,child);attach(child,id);result.success(map("engineId",id));return;
        case "destroyEngine":
          FlutterEngine target=children.remove(String.valueOf(args.get("engineId")));
          if(target==null){result.error("deep_unknown_engine",String.valueOf(args.get("engineId")),null);return;}
          result.success(true);main.post(target::destroy);return;
        case "detachPlugins":
          if(!children.isEmpty()){result.error("deep_children_alive","Destroy children before detach",null);return;}
          List<String> removed=new ArrayList<>();
          for(String name:PLUGINS){Class<? extends FlutterPlugin> type=pluginType(name);if(type!=null && engine.getPlugins().has(type)){engine.getPlugins().remove(type);removed.add(type.getSimpleName());}}
          event("plugins.detached",map("removed",removed));result.success(map("removed",removed,"engineRetainedForDiagnostics",true));return;
        case "heapSnapshot":
          File heap=new File(context.getFilesDir(),"sj-deep-"+packageName+"-"+(++heapCount)+".hprof");Debug.dumpHprofData(heap.getAbsolutePath());
          result.success(map("path",heap.getAbsolutePath(),"sizeBytes",heap.length(),"snapshot",snapshot()));return;
        case "closeRoot":Activity owner=activity.get();result.success(owner!=null);if(owner!=null) main.post(owner::finish);return;
        default:if(probe==null || !probe.onMethodCall(call,result,engine))result.notImplemented();
      }
    } catch(Throwable error) {event("host.error",map("method",call.method,"error",error.toString()));result.error("deep_host_error",error.toString(),null);}
  }
  public void event(String name, Map<String,Object> fields) {
    Map<String,Object> value=map("package",packageName,"sessionId",sessionId,"event",name,"sequence",++eventCount,"time",System.currentTimeMillis());value.putAll(fields);
    String line=new JSONObject(value).toString();write(new File(directory,"native-events.jsonl"),line+"\n",true);Log.i("SJDeepHost",line);
  }
  private void write(File path,String text,boolean append) {
    try(FileWriter writer=new FileWriter(path,append)){writer.write(text);}catch(Exception error){throw new IllegalStateException(error);}
  }
  public static Map<String,Object> map(Object... values) {
    Map<String,Object> map=new LinkedHashMap<>();for(int i=0;i<values.length;i+=2)map.put((String)values[i],values[i+1]);return map;
  }
  @Override public void onActivityResumed(Activity current) {if(current==activity.get()){foregrounds++;event("ability.foreground",map());
    if(backgroundResult!=null && backgrounds>backgroundBefore){MethodChannel.Result result=backgroundResult;backgroundResult=null;
      event("background.resume.completed",map("backgrounds",backgrounds-backgroundBefore,"foregrounds",foregrounds-foregroundBefore));
      result.success(map("backgrounds",backgrounds-backgroundBefore,"foregrounds",foregrounds-foregroundBefore));}}}
  @Override public void onActivityStopped(Activity current) {if(current==activity.get()){backgrounds++;event("ability.background",map());}}
  @Override public void onActivityDestroyed(Activity current) {if(current==activity.get())event("ability.destroy",map());}
  @Override public void onActivityCreated(Activity a,Bundle b){}
  @Override public void onActivityStarted(Activity a){}
  @Override public void onActivityPaused(Activity a){}
  @Override public void onActivitySaveInstanceState(Activity a,Bundle b){}
}
