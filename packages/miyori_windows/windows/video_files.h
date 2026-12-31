// Videos in and out: a smaller copy for the memory book, and its first frame.
#ifndef MIYORI_VIDEO_FILES_H_
#define MIYORI_VIDEO_FILES_H_

#include <flutter/encodable_value.h>
#include <flutter/method_result.h>

#include <memory>
#include <string>

namespace miyori {

using Reply = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>;

// H.264 and AAC in an MP4, 720 on the short side at most, never enlarged,
// small enough for an attachment. Answers true, or an error.
void CompressVideo(std::wstring source, std::wstring target, Reply reply);
// The first frame as a JPEG of 480 at most. Answers whether it was written.
void VideoThumbnail(std::wstring source, std::wstring target, Reply reply);

}  // namespace miyori

#endif  // MIYORI_VIDEO_FILES_H_
