WCPS IT REPAIR STATION USB v6
================================

WINDOWS QUICK START
1. Extract/copy this entire folder to the USB drive.
2. Double-click START-IT-REPAIR.bat.
3. Leave the PowerShell server window open.
4. Edge/Chrome opens automatically.
5. Allow camera/microphone permissions when prompted.
6. Use Start Quick Check for the guided workflow.

IMPORTANT v6 SERVER CHANGE
--------------------------
Older versions always used localhost:8080. If an older PowerShell server stayed open,
a newer web page could accidentally talk to the old backend. That is what can make the
System Info page work while newer CPU/RAM fields remain unavailable.

v6 no longer uses a fixed port. It automatically selects a free port from 8765-8799 and
opens that exact address. The Hardware page also verifies that it is talking to the v6
backend before accepting CPU/RAM data.

The selected URL, build, and server PID are written to ACTIVE-SERVER.txt while running.

HARDWARE METRICS
----------------
Current CPU utilization is collected from Windows using multiple fallbacks:
- Win32_Processor.LoadPercentage
- Win32_PerfFormattedData_PerfOS_Processor
- .NET System.Diagnostics.PerformanceCounter

Current RAM usage is calculated from current free/available physical memory and total
visible physical memory, with a performance-class fallback.

The Hardware status line reports the backend build, port, CPU source, memory source,
and any Windows collection errors to make troubleshooting much easier.

FEATURES
--------
- Dual simultaneous camera panels for Chromebook user-facing + world-facing cameras.
- Selectable cameras, microphone, and audio output.
- Up-to-5-second microphone recording/playback, waveform, and spectrogram.
- Left / both / right speaker tests with adjustable tone frequency.
- Windows, Chromebook, and Apple keyboard layouts with automatic default selection.
- Keyboard completion count and percentage.
- Mouse X/Y position, movement speed, distance, buttons, wheel, and movement chart.
- Gyroscope/orientation test when the browser/device exposes those sensors.
- Live Windows CPU load, memory usage/capacity, battery state/charge.
- Optional multi-worker CPU stress test.
- Manual pixel test start and color navigation.
- Guided Quick Check with explicit PASS/FAIL and failure notes.
- Closeout: Needs Parts, Nonrepairable, or Passed Tests.
- Individual retest controls and Restart All Tests.
- Windows serial auto-fill when usable SMBIOS/WMI data is available.
- TXT, HTML, and offline QR report export.

BROWSER / DEVICE LIMITS
-----------------------
- ChromeOS does not expose its hardware serial number to a normal webpage.
- Windows live CPU/RAM system metrics require the included PowerShell local server.
- A normal ChromeOS webpage does not expose system-wide CPU/RAM utilization in the same
  way Windows WMI/performance counters do.
- Gyroscope/orientation requires supported hardware and browser access.
- Audio-output selection depends on browser support for setSinkId.

STOP
----
Close the PowerShell server window, or run STOP-IT-REPAIR.bat for this v6 copy.
