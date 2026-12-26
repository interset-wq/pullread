package android.print;

import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;

/**
 * Drives WebView's PrintDocumentAdapter directly to a file descriptor.
 *
 * The SDK intentionally keeps LayoutResultCallback and WriteResultCallback
 * constructors package-private, so this small bridge lives in the same
 * package; the Dart side still owns the loopback server and output file.
 */
public final class PdfBridge {
    public interface Result {
        void onSuccess();

        void onError(String message);
    }

    private PdfBridge() {}

    public static void print(
            final PrintDocumentAdapter adapter,
            PrintAttributes attributes,
            final ParcelFileDescriptor destination,
            final Result result) {
        final boolean[] started = {false};
        final CancellationSignal cancellation = new CancellationSignal();
        adapter.onLayout(
                null,
                attributes,
                cancellation,
                new PrintDocumentAdapter.LayoutResultCallback() {
                    @Override
                    public void onLayoutFinished(PrintDocumentInfo info, boolean changed) {
                        if (started[0]) return;
                        started[0] = true;
                        try {
                            adapter.onWrite(
                                    new PageRange[] {PageRange.ALL_PAGES},
                                    destination,
                                    new CancellationSignal(),
                                    new PrintDocumentAdapter.WriteResultCallback() {
                                        @Override
                                        public void onWriteFinished(PageRange[] pages) {
                                            result.onSuccess();
                                        }

                                        @Override
                                        public void onWriteFailed(CharSequence error) {
                                            result.onError(
                                                    error != null
                                                            ? error.toString()
                                                            : "Write failed");
                                        }

                                        @Override
                                        public void onWriteCancelled() {
                                            result.onError("Write cancelled");
                                        }
                                    });
                        } catch (Throwable error) {
                            result.onError(
                                    error.getMessage() != null
                                            ? error.getMessage()
                                            : error.toString());
                        }
                    }

                    @Override
                    public void onLayoutFailed(CharSequence error) {
                        result.onError(
                                error != null ? error.toString() : "Layout failed");
                    }

                    @Override
                    public void onLayoutCancelled() {
                        result.onError("Layout cancelled");
                    }
                },
                new Bundle());
    }
}
