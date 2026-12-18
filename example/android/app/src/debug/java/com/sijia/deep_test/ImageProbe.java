package com.sijia.deep_test;

import android.content.Context;
import android.app.Activity;
import android.graphics.Rect;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.PixelCopy;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import io.flutter.embedding.android.FlutterSurfaceView;
import android.graphics.Bitmap;
import java.lang.ref.WeakReference;
import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import androidx.lifecycle.Lifecycle;
import com.sijia.flutter.sijia_image.SJImagePlugin;
import com.sijia.flutter.sijia_image.loader.SJImageLoader;
import com.sijia.flutter.sijia_image.loader.SJImageRequest;
import com.sijia.flutter.sijia_image.loader.SJMultiFrameImage;
import com.sijia.flutter.sijia_image.image.bytes.SJImageBytes;
import com.sijia.flutter.sijia_image.image.bytes.SJImageBytesManager;
import com.sijia.flutter.sijia_image.image.texture.SJImageTexture;
import com.sijia.flutter.sijia_image.image.texture.SJImageTextureManager;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import static com.sijia.deep_test.DeepTestHost.map;

/** Read-only observations of actual decoder results; no bitmap or engine is owned here. */
public final class ImageProbe implements DeepTestHost.Probe {
  private final List<Observed> observations=Collections.synchronizedList(new ArrayList<>());
  private final List<Map<String,Object>> childReports=new ArrayList<>();
  private final WeakReference<SJImagePlugin> plugin;
  private final WeakReference<Activity> activity;
  private final SJImageLoader.SJLoadImageDelegate delegate;
  private final class Observed {
    final SJImageRequest request;
    boolean completed;
    String error="";
    WeakReference<Bitmap> bitmap=new WeakReference<>(null);
    WeakReference<SJMultiFrameImage> multi=new WeakReference<>(null);
    int width,height,frameCount=1;
    Observed(SJImageRequest request){this.request=request;}
  }
  public ImageProbe(Activity owner,FlutterEngine engine) {
    activity=new WeakReference<>(owner);
    plugin=new WeakReference<>((SJImagePlugin)engine.getPlugins().get(SJImagePlugin.class));
    delegate=SJImageLoader.loadImageDelegate;
    SJImageLoader.loadImageDelegate=new SJImageLoader.SJLoadImageDelegate(){
      @Override public void load(Context context,SJImageRequest request,SJImageLoader.SJLoadImageResponse response) {
        Observed item=new Observed(request);observations.add(item);
        delegate.load(context,request,new SJImageLoader.SJLoadImageResponse(){
          @Override public void success(SJImageRequest result,Bitmap bitmap){
            item.bitmap=new WeakReference<>(bitmap);item.width=bitmap.getWidth();item.height=bitmap.getHeight();item.completed=true;response.success(result,bitmap);
          }
          @Override public void success(SJImageRequest result,SJMultiFrameImage image){
            item.multi=new WeakReference<>(image);item.width=image.getWidth();item.height=image.getHeight();item.frameCount=image.getFrameCount();
            item.bitmap=new WeakReference<>(image.getFirstFrame());item.completed=true;response.success(result,image);
          }
          @Override public void fail(SJImageRequest result,String error){item.error=error;item.completed=true;response.fail(result,error);}
        });
      }
      @Override public void cancel(Context context,SJImageRequest request){delegate.cancel(context,request);}
    };
  }
  private static Object field(Object object,String name) {
    if(object==null)return null;
    for(Class<?> type=object instanceof Class?(Class<?>)object:object.getClass();type!=null;type=type.getSuperclass()) {
      try {Field f=type.getDeclaredField(name);f.setAccessible(true);return f.get(object instanceof Class?null:object);}
      catch(NoSuchFieldException ignored){}catch(Exception error){throw new IllegalStateException(error);}
    }
    return null;
  }
  private static int size(Object value){return value instanceof Map?((Map)value).size():-1;}
  private static Bitmap copyBitmap(Bitmap bitmap){
    return bitmap==null || bitmap.isRecycled()?null:bitmap.copy(Bitmap.Config.ARGB_8888,false);
  }
  private Bitmap bitmapCopy(Observed item) {
    SJImageBytes bytes=SJImageBytesManager.get(item.request);
    if(bytes!=null)return copyBitmap((Bitmap)field(bytes,"bitmap"));
    SJImageTexture texture=SJImageTextureManager.get(item.request);
    Object lock=field(texture,"mLock");
    if(lock!=null)synchronized(lock){
      Object frame=field(texture,"mLastFrame");Bitmap snapshot=(Bitmap)field(frame,"bitmap");
      if(snapshot!=null && !snapshot.isRecycled())return copyBitmap(snapshot);
    }
    SJMultiFrameImage multi=item.multi.get();
    return copyBitmap(multi==null?item.bitmap.get():multi.getCurrentFrame());
  }
  private static long bitmapHash(Bitmap bitmap){
    if(bitmap==null || bitmap.isRecycled())return -1;
    Bitmap rgba=bitmap.getConfig()==Bitmap.Config.ARGB_8888?bitmap:copyBitmap(bitmap);
    try{
      java.nio.ByteBuffer pixels=java.nio.ByteBuffer.allocate(rgba.getByteCount());rgba.copyPixelsToBuffer(pixels);
      long hash=2166136261L;int stride=rgba.getRowBytes();
      for(int y=0;y<rgba.getHeight();y++)for(int x=0;x<rgba.getWidth()*4;x++)hash=((hash^(pixels.get(y*stride+x)&255))*16777619L)&0xffffffffL;
      return hash;
    }finally{if(rgba!=bitmap)rgba.recycle();}
  }
  @Override public Map<String,Object> snapshot(){
    List<Object> rows=new ArrayList<>();int bytes=0,textures=0,completed=0,alive=0;
    synchronized(observations){for(Observed item:observations){
      boolean bm=SJImageBytesManager.get(item.request)!=null,tm=SJImageTextureManager.get(item.request)!=null;
      if(bm)bytes++;if(tm)textures++;if(item.completed)completed++;
      if(item.multi.get()!=null)alive++;
      SJMultiFrameImage multi=item.multi.get();
      SJImageTexture texture=SJImageTextureManager.get(item.request);
      Object version;Object textureLock=field(texture,"mLock");
      if(textureLock!=null)synchronized(textureLock){version=field(texture,"mFrameVersion");}
      else version=field(texture,"mFrameVersion");
      rows.add(map("requestId",item.request.requestId,"pluginId",item.request.pluginId,"url",item.request.url,
        "requestedWidth",item.request.width,"requestedHeight",item.request.height,"scale",Double.isFinite(item.request.scale)?item.request.scale:String.valueOf(item.request.scale),
        "completed",item.completed,"error",item.error,"width",item.width,"height",item.height,"bytesManaged",bm,"textureManaged",tm,
        "frameCount",item.frameCount,"currentIndex",multi==null?-1:multi.getFrameIndex(),"multiAlive",multi!=null,
        "textureFrameVersion",version instanceof Number?version:-1,"textureBackend",texture==null?"":texture.getClass().getSimpleName()));
    }}
    SJImagePlugin root=plugin.get();
    // 从目标插件读取状态；诊断结果不保存插件或生命周期对象。
    Object lifecycle=field(root,"mLifecycle");
    Object appObserver=field(lifecycle,"mAppLifecycleObserver");
    Object appLifecycle=field(lifecycle,"mAppLifecycle");
    Object background=field(root,"mAppInBackground");
    return map("observerInstalled",root!=null && appObserver!=null,"observedRequests",rows.size(),"loadStarted",rows.size(),"loadCompleted",completed,
      "knownBytesCount",bytes,"knownTextureCount",textures,"imageAliveCount",alive,"records",rows,"childReports",childReports,
      "pluginRequestEntries",size(field(root,"mRequestManager")),"delegateRequestEntries",size(field(delegate,"mRequestManager")),
      "globalBytesManagerSize",size(field(SJImageBytesManager.class,"mCached")),"globalTextureManagerSize",size(field(SJImageTextureManager.class,"mCached")),
      "nativeBackground",background instanceof AtomicBoolean?((AtomicBoolean)background).get():null,
      "appObserverInstalled",appObserver!=null,"engineAttached",field(root,"mBinding")!=null,
      "activityAttached",field(lifecycle,"mActivityBinding")!=null,
      "appLifecycleState",appLifecycle instanceof Lifecycle?((Lifecycle)appLifecycle).getCurrentState().name():null);
  }
  private Map<String,Object> engineState(FlutterEngine engine) {
    SJImagePlugin current=(SJImagePlugin)engine.getPlugins().get(SJImagePlugin.class);
    Object lifecycle=field(current,"mLifecycle");
    Object background=field(current,"mAppInBackground");
    Object appLifecycle=field(lifecycle,"mAppLifecycle");
    return map("pluginRegistered",current!=null,"engineAttached",field(current,"mBinding")!=null,
      "nativeBackground",background instanceof AtomicBoolean?((AtomicBoolean)background).get():null,
      "appObserverInstalled",field(lifecycle,"mAppLifecycleObserver")!=null,
      "activityAttached",field(lifecycle,"mActivityBinding")!=null,
      "appLifecycleState",appLifecycle instanceof Lifecycle?((Lifecycle)appLifecycle).getCurrentState().name():null);
  }
  @Override public boolean onMethodCall(MethodCall call,MethodChannel.Result result,FlutterEngine engine){
    if(call.method.equals("probe.childReady")){Map<?,?>args=(Map<?,?>)call.arguments;childReports.add(map("engineId",args.get("engineId"),"requestCompleted",args.get("requestCompleted"),"success",args.get("success"),"response",args.get("response"),"error",args.get("error"),"dartLifecycle",args.get("dartLifecycle"),"dartBackground",args.get("dartBackground"),"backgroundTest",args.get("backgroundTest"),"expectedRejected",args.get("expectedRejected"),"engineState",engineState(engine)));result.success(null);return true;}
    if(call.method.equals("probe.screenPixel")){
      screenPixel(call,result);return true;
    }
    if(!call.method.equals("probe.pixels"))return false;
    try {
      Map<?,?> args=(Map<?,?>)call.arguments;String id=String.valueOf(args.get("requestId"));Observed item=null;
      synchronized(observations){for(int i=observations.size()-1;i>=0;i--)if(observations.get(i).request.requestId.equals(id)){item=observations.get(i);break;}}
      if(item==null)throw new IllegalStateException("No actual observed request "+id);
      Bitmap b=bitmapCopy(item);
      try {if(b==null || b.isRecycled())throw new IllegalStateException("Bitmap not available");
      int width=b.getWidth(),height=b.getHeight();int[] pixels=new int[width*height];b.getPixels(pixels,0,width,0,0,width,height);long hash=2166136261L;
      hash=bitmapHash(b);
      int center=pixels[(height/2)*width+width/2];List<Integer>rgba=java.util.Arrays.asList((center>>>16)&255,(center>>>8)&255,center&255,(center>>>24)&255);
      SJMultiFrameImage multi=item.multi.get();
      result.success(map("requestId",id,"width",width,"height",height,"rowBytes",b.getRowBytes(),"rgbaHash",hash,"centerRgba",rgba,
        "frameCount",item.frameCount,"frameIndex",multi==null?0:multi.getFrameIndex(),"frameIndexKnown",multi==null || item.frameCount>0,
        "textureRgbaHash",SJImageTextureManager.get(item.request)==null?-1:hash,
        "loaderRgbaHash",bitmapHash(multi==null?item.bitmap.get():multi.getCurrentFrame())));
      }finally{if(b!=null && !b.isRecycled())b.recycle();}
    }catch(Throwable error){result.error("image_probe_pixels",error.toString(),null);}
    return true;
  }
  private static SurfaceView flutterSurface(View view){
    if(view instanceof FlutterSurfaceView)return (SurfaceView)view;
    if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int n=0;n<group.getChildCount();n++){
      SurfaceView found=flutterSurface(group.getChildAt(n));if(found!=null)return found;
    }}
    return null;
  }
  /** Public Android copy of the actual Flutter output surface, including external textures. */
  private void screenPixel(MethodCall call,MethodChannel.Result result){
    Activity owner=activity.get();
    SurfaceView surface=owner==null?null:flutterSurface(owner.getWindow().getDecorView());
    if(Build.VERSION.SDK_INT<26 || surface==null || surface.getWidth()<=0 || surface.getHeight()<=0){
      result.error("image_probe_readback_unavailable","A live FlutterSurfaceView and API 26+ are required",null);return;
    }
    Map<?,?>args=(Map<?,?>)call.arguments;
    double xr=((Number)args.get("xRatio")).doubleValue(),yr=((Number)args.get("yRatio")).doubleValue();
    int x=Math.max(0,Math.min(surface.getWidth()-1,(int)Math.floor(xr*surface.getWidth())));
    int y=Math.max(0,Math.min(surface.getHeight()-1,(int)Math.floor(yr*surface.getHeight())));
    Bitmap capture=Bitmap.createBitmap(1,1,Bitmap.Config.ARGB_8888);
    try{
      PixelCopy.request(surface,new Rect(x,y,x+1,y+1),capture,status->{
        try{
          if(status!=PixelCopy.SUCCESS){result.error("image_probe_readback_failed","PixelCopy status="+status,null);return;}
          int color=capture.getPixel(0,0);
          result.success(map("rgba",java.util.Arrays.asList((color>>>16)&255,(color>>>8)&255,color&255,(color>>>24)&255),
            "method","PixelCopy FlutterSurfaceView","surfaceX",x,"surfaceY",y));
        }finally{capture.recycle();}
      },new Handler(Looper.getMainLooper()));
    }catch(RuntimeException error){capture.recycle();result.error("image_probe_readback_failed",error.toString(),null);}
  }

}
