package org.webrtc.audio;

import java.nio.ByteBuffer;

/** AstraGram: lets the app change a call's sound in place, 16-bit samples of about 10 ms at a time. */
public interface AstraAudioHook {
  AstraAudioHook[] CURRENT = new AstraAudioHook[1];

  void onCapture(ByteBuffer buffer, int bytes, int sampleRate, int channels);

  void onPlayout(ByteBuffer buffer, int bytes, int sampleRate, int channels);
}
