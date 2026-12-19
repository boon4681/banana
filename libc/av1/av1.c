#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <dav1d/dav1d.h>
#include <nestegg/nestegg.h>
#include <opus_multistream.h>

#define BANANA_AV1_NONE 0
#define BANANA_AV1_VIDEO 1
#define BANANA_AV1_AUDIO 2
#define BANANA_AV1_END 3

#define BANANA_AV1_OK 0
#define BANANA_AV1_NOT_WEBM 1
#define BANANA_AV1_NO_STREAMS 2
#define BANANA_AV1_FAILED 3

#define OPUS_MAX_FRAME 5760

typedef struct banana_av1_io {
    int64_t (*read)(void *buffer, size_t length, void *user);
    int (*seek)(int64_t offset, int whence, void *user);
    int64_t (*tell)(void *user);
    void *user;
} banana_av1_io;

typedef struct banana_av1_info {
    int32_t width;
    int32_t height;
    double duration;
    int32_t has_video;
    int32_t has_audio;
    int32_t channels;
    int32_t sample_rate;
    int32_t color_matrix;
} banana_av1_info;

typedef struct banana_av1_frame {
    int32_t kind;
    double time;
    const uint8_t *planes[3];
    int64_t strides[2];
    int32_t width;
    int32_t height;
    int32_t bits;
    int32_t layout;
    const float *samples;
    int32_t sample_frames;
} banana_av1_frame;

typedef struct banana_av1 {
    nestegg *demuxer;
    Dav1dContext *video;
    OpusMSDecoder *audio;
    unsigned int video_track;
    unsigned int audio_track;
    int has_video;
    int has_audio;
    int channels;
    int pre_skip;
    int skip_left;
    int ended;
    Dav1dData pending;
    Dav1dPicture picture;
    float *pcm;
} banana_av1;

static int color_matrix(const nestegg_video_params *params, int height) {
    int bt709;
    switch (params->matrix_coefficients) {
    case 1: bt709 = 1; break;
    case 5:
    case 6: bt709 = 0; break;
    default: bt709 = height >= 720; break;
    }
    int full = params->range == 2;
    if (bt709) return full ? 3 : 1;
    return full ? 2 : 0;
}

static int open_audio(banana_av1 *d, unsigned int track, banana_av1_info *info) {
    unsigned char *head = NULL;
    size_t length = 0;
    if (nestegg_track_codec_data(d->demuxer, track, 0, &head, &length) != 0 || length < 19) return 0;
    if (memcmp(head, "OpusHead", 8) != 0) return 0;
    int channels = head[9];
    int pre_skip = head[10] | (head[11] << 8);
    int family = head[18];
    int streams = 1;
    int coupled = channels > 1 ? 1 : 0;
    unsigned char mapping[255] = {0, 1};
    if (family != 0) {
        if (length < (size_t)(21 + channels)) return 0;
        streams = head[19];
        coupled = head[20];
        memcpy(mapping, head + 21, (size_t)channels);
    } else if (channels > 2) {
        return 0;
    }
    if (channels <= 0) return 0;
    int error = 0;
    d->audio = opus_multistream_decoder_create(48000, channels, streams, coupled, mapping, &error);
    if (error != OPUS_OK || d->audio == NULL) return 0;
    d->pcm = malloc(sizeof(float) * OPUS_MAX_FRAME * (size_t)channels);
    if (d->pcm == NULL) return 0;
    d->audio_track = track;
    d->channels = channels;
    d->pre_skip = pre_skip;
    d->skip_left = pre_skip;
    info->channels = channels;
    info->sample_rate = 48000;
    return 1;
}

static int open_video(banana_av1 *d, unsigned int track, banana_av1_info *info) {
    nestegg_video_params params;
    if (nestegg_track_video_params(d->demuxer, track, &params) != 0) return 0;
    Dav1dSettings settings;
    dav1d_default_settings(&settings);
    settings.n_threads = 0;
    settings.max_frame_delay = 0;
    if (dav1d_open(&d->video, &settings) < 0) return 0;
    d->video_track = track;
    info->width = (int32_t)(params.width - params.crop_left - params.crop_right);
    info->height = (int32_t)(params.height - params.crop_top - params.crop_bottom);
    info->color_matrix = color_matrix(&params, info->height);
    return 1;
}

void banana_av1_close(banana_av1 *d) {
    if (d == NULL) return;
    dav1d_data_unref(&d->pending);
    dav1d_picture_unref(&d->picture);
    if (d->video) dav1d_close(&d->video);
    if (d->audio) opus_multistream_decoder_destroy(d->audio);
    if (d->demuxer) nestegg_destroy(d->demuxer);
    free(d->pcm);
    free(d);
}

banana_av1 *banana_av1_open(const banana_av1_io *io, banana_av1_info *info, int32_t *error) {
    memset(info, 0, sizeof(*info));
    banana_av1 *d = calloc(1, sizeof(banana_av1));
    if (d == NULL) {
        *error = BANANA_AV1_FAILED;
        return NULL;
    }
    nestegg_io nio = {io->read, io->seek, io->tell, io->user};
    if (nestegg_init(&d->demuxer, nio, NULL, -1) != 0) {
        d->demuxer = NULL;
        banana_av1_close(d);
        *error = BANANA_AV1_NOT_WEBM;
        return NULL;
    }
    unsigned int count = 0;
    nestegg_track_count(d->demuxer, &count);
    for (unsigned int track = 0; track < count; track++) {
        int type = nestegg_track_type(d->demuxer, track);
        int codec = nestegg_track_codec_id(d->demuxer, track);
        if (type == NESTEGG_TRACK_VIDEO && codec == NESTEGG_CODEC_AV1 && !d->has_video) {
            d->has_video = open_video(d, track, info);
        } else if (type == NESTEGG_TRACK_AUDIO && codec == NESTEGG_CODEC_OPUS && !d->has_audio) {
            d->has_audio = open_audio(d, track, info);
        }
    }
    if (!d->has_video && !d->has_audio) {
        banana_av1_close(d);
        *error = BANANA_AV1_NO_STREAMS;
        return NULL;
    }
    uint64_t duration = 0;
    if (nestegg_duration(d->demuxer, &duration) == 0) info->duration = (double)duration / 1e9;
    info->has_video = d->has_video;
    info->has_audio = d->has_audio;
    *error = BANANA_AV1_OK;
    return d;
}

static int output_picture(banana_av1 *d, banana_av1_frame *frame) {
    Dav1dPicture *p = &d->picture;
    frame->kind = BANANA_AV1_VIDEO;
    frame->time = (double)p->m.timestamp / 1e9;
    frame->planes[0] = p->data[0];
    frame->planes[1] = p->data[1];
    frame->planes[2] = p->data[2];
    frame->strides[0] = (int64_t)p->stride[0];
    frame->strides[1] = (int64_t)p->stride[1];
    frame->width = p->p.w;
    frame->height = p->p.h;
    frame->bits = p->p.bpc;
    frame->layout = (int32_t)p->p.layout;
    return BANANA_AV1_VIDEO;
}

static int decode_audio(banana_av1 *d, nestegg_packet *packet, uint64_t timestamp, banana_av1_frame *frame) {
    unsigned int count = 0;
    nestegg_packet_count(packet, &count);
    int total = 0;
    for (unsigned int i = 0; i < count; i++) {
        unsigned char *data = NULL;
        size_t length = 0;
        if (nestegg_packet_data(packet, i, &data, &length) != 0) continue;
        int room = OPUS_MAX_FRAME - total;
        if (room <= 0) break;
        int decoded = opus_multistream_decode_float(d->audio, data, (opus_int32)length, d->pcm + (size_t)total * (size_t)d->channels, room, 0);
        if (decoded > 0) total += decoded;
    }
    int skip = 0;
    if (d->skip_left > 0) {
        skip = d->skip_left < total ? d->skip_left : total;
        d->skip_left -= skip;
    }
    if (total - skip <= 0) return BANANA_AV1_NONE;
    frame->kind = BANANA_AV1_AUDIO;
    frame->time = (double)timestamp / 1e9 + (double)skip / 48000.0;
    frame->samples = d->pcm + (size_t)skip * (size_t)d->channels;
    frame->sample_frames = total - skip;
    return BANANA_AV1_AUDIO;
}

static int queue_video(banana_av1 *d, nestegg_packet *packet, uint64_t timestamp) {
    unsigned int count = 0;
    nestegg_packet_count(packet, &count);
    size_t size = 0;
    for (unsigned int i = 0; i < count; i++) {
        unsigned char *data = NULL;
        size_t length = 0;
        if (nestegg_packet_data(packet, i, &data, &length) == 0) size += length;
    }
    if (size == 0) return 1;
    uint8_t *buffer = dav1d_data_create(&d->pending, size);
    if (buffer == NULL) return 0;
    for (unsigned int i = 0; i < count; i++) {
        unsigned char *data = NULL;
        size_t length = 0;
        if (nestegg_packet_data(packet, i, &data, &length) != 0) continue;
        memcpy(buffer, data, length);
        buffer += length;
    }
    d->pending.m.timestamp = (int64_t)timestamp;
    return 1;
}

int32_t banana_av1_read(banana_av1 *d, banana_av1_frame *frame) {
    memset(frame, 0, sizeof(*frame));
    dav1d_picture_unref(&d->picture);
    for (;;) {
        if (d->has_video) {
            if (d->pending.sz > 0) {
                int sent = dav1d_send_data(d->video, &d->pending);
                if (sent < 0 && sent != DAV1D_ERR(EAGAIN)) return -1;
            }
            int got = dav1d_get_picture(d->video, &d->picture);
            if (got == 0) return output_picture(d, frame);
            if (got != DAV1D_ERR(EAGAIN)) return -1;
            if (d->pending.sz > 0) continue;
        }
        if (d->ended) {
            frame->kind = BANANA_AV1_END;
            return BANANA_AV1_END;
        }
        nestegg_packet *packet = NULL;
        int read = nestegg_read_packet(d->demuxer, &packet);
        if (read <= 0) {
            d->ended = 1;
            continue;
        }
        unsigned int track = 0;
        uint64_t timestamp = 0;
        nestegg_packet_track(packet, &track);
        nestegg_packet_tstamp(packet, &timestamp);
        int kind = BANANA_AV1_NONE;
        if (d->has_video && track == d->video_track) {
            if (!queue_video(d, packet, timestamp)) {
                nestegg_free_packet(packet);
                return -1;
            }
        } else if (d->has_audio && track == d->audio_track) {
            kind = decode_audio(d, packet, timestamp, frame);
        }
        nestegg_free_packet(packet);
        if (kind == BANANA_AV1_AUDIO) return kind;
    }
}

int32_t banana_av1_seek(banana_av1 *d, double seconds) {
    if (seconds < 0) seconds = 0;
    unsigned int track = d->has_video ? d->video_track : d->audio_track;
    if (nestegg_track_seek(d->demuxer, track, (uint64_t)(seconds * 1e9)) != 0) return -1;
    dav1d_data_unref(&d->pending);
    dav1d_picture_unref(&d->picture);
    if (d->video) dav1d_flush(d->video);
    if (d->audio) {
        opus_multistream_decoder_ctl(d->audio, OPUS_RESET_STATE);
        d->skip_left = seconds == 0 ? d->pre_skip : 0;
    }
    d->ended = 0;
    return 0;
}
