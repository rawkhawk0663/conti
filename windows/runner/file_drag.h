#ifndef RUNNER_FILE_DRAG_H_
#define RUNNER_FILE_DRAG_H_

#include <flutter/binary_messenger.h>

// Kanal "conti/drag": eine Datei aus Conti in ein anderes Programm ziehen
// (z. B. das PDF einer Rechnung in eine E-Mail).
void RegisterFileDragChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_FILE_DRAG_H_
