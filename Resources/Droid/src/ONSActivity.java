package org.umineko_project.onscripter_ru;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.widget.RelativeLayout;

import org.libsdl.app.SDLActivity;

public class ONSActivity extends SDLActivity {
	private FastForwardButton mFastForward;

	@Override
	protected void onCreate(Bundle savedInstanceState) {
		super.onCreate(savedInstanceState);
		if (mBrokenLibraries || mLayout == null)
			return;

		// Hold-to-skip overlay: holding it is the same as holding Left Ctrl.
		float density = getResources().getDisplayMetrics().density;
		int size      = (int)(52 * density);
		int margin    = (int)(20 * density);

		mFastForward = new FastForwardButton(this);
		RelativeLayout.LayoutParams params = new RelativeLayout.LayoutParams(size, size);
		params.addRule(RelativeLayout.ALIGN_PARENT_TOP);
		params.addRule(RelativeLayout.ALIGN_PARENT_RIGHT);
		params.setMargins(0, margin, margin, 0);
		mLayout.addView(mFastForward, params);
	}

	@Override
	protected void onPause() {
		// Never leave Ctrl stuck down when the app goes away mid-hold.
		if (mFastForward != null)
			mFastForward.release();
		super.onPause();
	}

	@Override
	public void onWindowFocusChanged(boolean hasFocus) {
		if (!hasFocus && mFastForward != null)
			mFastForward.release();
		super.onWindowFocusChanged(hasFocus);
	}

	private static class FastForwardButton extends View {
		private final Paint mFill   = new Paint(Paint.ANTI_ALIAS_FLAG);
		private final Paint mStroke = new Paint(Paint.ANTI_ALIAS_FLAG);
		private final Paint mIcon   = new Paint(Paint.ANTI_ALIAS_FLAG);
		private final Path mPath    = new Path();
		private boolean mHeld;

		FastForwardButton(Context context) {
			super(context);
			mFill.setStyle(Paint.Style.FILL);
			mFill.setColor(0xFF000000);
			mStroke.setStyle(Paint.Style.STROKE);
			mStroke.setColor(0xFFFFFFFF);
			mStroke.setStrokeWidth(1.5f * context.getResources().getDisplayMetrics().density);
			mIcon.setStyle(Paint.Style.FILL);
			mIcon.setColor(0xFFFFFFFF);
		}

		void release() {
			if (!mHeld)
				return;
			mHeld = false;
			SDLActivity.onNativeKeyUp(KeyEvent.KEYCODE_CTRL_LEFT);
			invalidate();
		}

		@Override
		public boolean onTouchEvent(MotionEvent event) {
			switch (event.getActionMasked()) {
				case MotionEvent.ACTION_DOWN:
					if (!mHeld) {
						mHeld = true;
						SDLActivity.onNativeKeyDown(KeyEvent.KEYCODE_CTRL_LEFT);
						invalidate();
					}
					return true;
				case MotionEvent.ACTION_UP:
				case MotionEvent.ACTION_CANCEL:
					release();
					return true;
				default:
					return true;
			}
		}

		@Override
		protected void onDraw(Canvas canvas) {
			float w  = getWidth();
			float h  = getHeight();
			float cx = w / 2;
			float cy = h / 2;
			float r  = Math.min(w, h) / 2 - mStroke.getStrokeWidth();

			mFill.setAlpha(mHeld ? 110 : 45);
			mStroke.setAlpha(mHeld ? 200 : 80);
			mIcon.setAlpha(mHeld ? 230 : 110);

			canvas.drawCircle(cx, cy, r, mFill);
			canvas.drawCircle(cx, cy, r, mStroke);

			// Two chevrons: ">>"
			float th = r * 0.42f; // half height of a triangle
			float tw = r * 0.42f; // width of a triangle
			float x0 = cx - tw + r * 0.04f;
			mPath.reset();
			mPath.moveTo(x0, cy - th);
			mPath.lineTo(x0 + tw, cy);
			mPath.lineTo(x0, cy + th);
			mPath.close();
			mPath.moveTo(x0 + tw, cy - th);
			mPath.lineTo(x0 + 2 * tw, cy);
			mPath.lineTo(x0 + tw, cy + th);
			mPath.close();
			canvas.drawPath(mPath, mIcon);
		}
	}
}
