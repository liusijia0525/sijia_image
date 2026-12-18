package com.sijia.flutter.sijia_image_example.deep_test;
import android.os.Bundle;
import android.content.Intent;
import com.sijia.flutter.sijia_image_example.MainActivity;
import com.sijia.deep_test.DeepTestHost;
import com.sijia.deep_test.ImageProbe;

/** Only present in debug examples; normal MainActivity and production plugin remain unchanged. */
public final class DeepTestActivity extends MainActivity {
  @Override protected void onCreate(Bundle state) {
    super.onCreate(state);
    DeepTestHost.attachRoot(this,getFlutterEngine(),new ImageProbe(this,getFlutterEngine()),engine -> {});
  }
  @Override protected void onNewIntent(Intent intent) {
    super.onNewIntent(intent);setIntent(intent);
    if(intent.getBooleanExtra("sjDeepRunAgain",false))DeepTestHost.shared().runAgain();
  }
}
