package org.umineko_project.onscripter_ru;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.Settings;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.io.File;

/**
 * Entry activity.
 *
 * The engine reads game data and writes saves in <shared storage>/ONScripter-RU/
 * (see FileIO::getLaunchDir). On Android 11+ arbitrary files outside of the app
 * sandbox are only reachable with "All files access" (MANAGE_EXTERNAL_STORAGE),
 * on 6.0-10 with the legacy storage runtime permission. This activity obtains
 * that access, makes sure the folder exists and then starts the SDL activity.
 */
public class ONSLauncherActivity extends Activity {
	private static final String TAG = "ONScripter-RU";
	// Must match the provider name passed to FileIO::init in Loader.cpp
	private static final String GAME_DIR = "ONScripter-RU";
	private static final int REQUEST_LEGACY_STORAGE = 1;

	private TextView mMessage;
	private Button mAction;
	private boolean mStarted;

	@Override
	protected void onCreate(Bundle savedInstanceState) {
		super.onCreate(savedInstanceState);

		int pad = (int)TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 24, getResources().getDisplayMetrics());

		LinearLayout root = new LinearLayout(this);
		root.setOrientation(LinearLayout.VERTICAL);
		root.setGravity(Gravity.CENTER);
		root.setPadding(pad, pad, pad, pad);
		root.setFitsSystemWindows(true);

		mMessage = new TextView(this);
		mMessage.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
		mMessage.setGravity(Gravity.CENTER);
		root.addView(mMessage);

		mAction = new Button(this);
		LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
			LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
		lp.topMargin = pad;
		root.addView(mAction, lp);

		setContentView(root);
	}

	@Override
	protected void onResume() {
		super.onResume();
		if (mStarted)
			return;

		if (!hasStorageAccess()) {
			mMessage.setText("ONScripter-RU needs access to shared storage to read game files from\n\n" +
				getGameDir().getAbsolutePath() + "\n\nPlease allow \"All files access\" on the next screen.");
			mAction.setText("Grant access");
			mAction.setOnClickListener(new View.OnClickListener() {
				@Override
				public void onClick(View v) {
					requestStorageAccess();
				}
			});
			return;
		}

		File dir = getGameDir();
		if (!dir.isDirectory() && !dir.mkdirs())
			Log.w(TAG, "Unable to create " + dir.getAbsolutePath());

		String[] contents = dir.list();
		if (contents == null || contents.length == 0) {
			mMessage.setText("No game data found.\n\nCopy your game files into\n\n" + dir.getAbsolutePath() +
				"\n\nand press Start.");
			mAction.setText("Start");
			mAction.setOnClickListener(new View.OnClickListener() {
				@Override
				public void onClick(View v) {
					startEngine();
				}
			});
			return;
		}

		startEngine();
	}

	private File getGameDir() {
		return new File(Environment.getExternalStorageDirectory(), GAME_DIR);
	}

	private boolean hasStorageAccess() {
		if (Build.VERSION.SDK_INT >= 30)
			return Environment.isExternalStorageManager();
		if (Build.VERSION.SDK_INT >= 23)
			return checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED;
		return true;
	}

	private void requestStorageAccess() {
		if (Build.VERSION.SDK_INT >= 30) {
			try {
				startActivity(new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
					Uri.parse("package:" + getPackageName())));
			} catch (Exception e) {
				startActivity(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
			}
		} else if (Build.VERSION.SDK_INT >= 23) {
			requestPermissions(new String[] {
				Manifest.permission.READ_EXTERNAL_STORAGE,
				Manifest.permission.WRITE_EXTERNAL_STORAGE
			}, REQUEST_LEGACY_STORAGE);
		}
	}

	@Override
	public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
		// onResume runs right after the permission dialog is dismissed and re-checks access.
		super.onRequestPermissionsResult(requestCode, permissions, grantResults);
	}

	private void startEngine() {
		mStarted = true;
		Intent intent = new Intent(this, ONSActivity.class);
		startActivity(intent);
		finish();
	}
}
