#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>
#include <time.h>

#include <glib.h>
#include <glib/gstdio.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <plist/plist.h>
#include <libusb-1.0/libusb.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <itdb.h>
#include <itdb_device.h>
#include <CommonCrypto/CommonCryptor.h>

#define APPLE_VID 0x05ac

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/* 若支持 SQLite 的机型（如 nano 5G / Hash72）缺少 HashInfo，从现有 iTunesCDB/iTunesDB 离线提取并生成 */
static bool bootstrap_hashinfo_on_mount(const char *mount_path, Itdb_Device *dev) {
    if (!mount_path || !dev) return false;
    if (!itdb_device_supports_sqlite_db(dev)) return true;

    ItdbChecksumType cs = itdb_device_get_checksum_type(dev);
    if (cs != ITDB_CHECKSUM_HASH72 && cs != ITDB_CHECKSUM_HASH58) return true;

    gchar *hashinfo_path = g_build_filename(mount_path, "iPod_Control", "Device", "HashInfo", NULL);
    if (g_file_test(hashinfo_path, G_FILE_TEST_EXISTS)) {
        g_free(hashinfo_path);
        return true;
    }

    const gchar *uuid_str = itdb_device_get_uuid(dev);
    if (!uuid_str || strlen(uuid_str) < 16) {
        g_free(hashinfo_path);
        return false;
    }

    uint8_t uuid_bytes[20];
    memset(uuid_bytes, 0, sizeof(uuid_bytes));
    size_t ulen = strlen(uuid_str);
    for (size_t i = 0; i + 1 < ulen && (i / 2) < sizeof(uuid_bytes); i += 2) {
        int hi = hex_nibble(uuid_str[i]);
        int lo = hex_nibble(uuid_str[i + 1]);
        if (hi < 0 || lo < 0) break;
        uuid_bytes[i / 2] = (uint8_t)((hi << 4) | lo);
    }

    static const uint8_t aes_key[16] = {
        0x61, 0x8c, 0xa1, 0x0d, 0xc7, 0xf5, 0x7f, 0xd3,
        0xb4, 0x72, 0x3e, 0x08, 0x15, 0x74, 0x63, 0xd7
    };

    const char *candidates[2] = { "iTunesCDB", "iTunesDB" };
    bool extracted = false;
    for (int i = 0; i < 2 && !extracted; i++) {
        gchar *db_path = g_build_filename(mount_path, "iPod_Control", "iTunes", candidates[i], NULL);
        if (g_file_test(db_path, G_FILE_TEST_EXISTS)) {
            gchar *contents = NULL;
            gsize len = 0;
            if (g_file_get_contents(db_path, &contents, &len, NULL) && contents) {
                if (len >= 0xA0 && memcmp(contents, "mhbd", 4) == 0 &&
                    (unsigned char)contents[0x72] == 0x01 && (unsigned char)contents[0x73] == 0x00) {
                    uint8_t sig[46];
                    memcpy(sig, contents + 0x72, 46);

                    /* 按 libgpod 规则清零 db_id / hash58 / hash72 后计算 SHA1 */
                    memset(contents + 0x18, 0, 8);
                    memset(contents + 0x32, 0, 20);
                    memset(contents + 0x72, 0, 46);

                    uint8_t sha1[20];
                    gsize sha1_len = sizeof(sha1);
                    GChecksum *cksum = g_checksum_new(G_CHECKSUM_SHA1);
                    g_checksum_update(cksum, (const guchar *)contents, (gssize)len);
                    g_checksum_get_digest(cksum, sha1, &sha1_len);
                    g_checksum_free(cksum);

                    uint8_t iv[16];
                    size_t out_len = 0;
                    CCCryptorStatus st = CCCrypt(
                        kCCDecrypt,
                        kCCAlgorithmAES,
                        0,
                        aes_key,
                        sizeof(aes_key),
                        sha1,
                        sig + 14,
                        16,
                        iv,
                        sizeof(iv),
                        &out_len
                    );
                    if (st == kCCSuccess && out_len == 16) {
                        uint8_t hash_info[54];
                        memcpy(hash_info, "HASHv0", 6);
                        memcpy(hash_info + 6, uuid_bytes, 20);
                        memcpy(hash_info + 26, sig + 2, 12);
                        memcpy(hash_info + 38, iv, 16);
                        if (g_file_set_contents(hashinfo_path, (const gchar *)hash_info, sizeof(hash_info), NULL)) {
                            extracted = true;
                        }
                    }
                }
                g_free(contents);
            }
        }
        g_free(db_path);
    }

    g_free(hashinfo_path);
    return extracted;
}

static bool is_classic_mass_storage_ipod_pid(uint16_t pid) {
    if (pid >= 0x1201 && pid <= 0x1267) return true;
    if (pid >= 0x1300 && pid <= 0x1303) return true;
    return false;
}

static bool is_apple_ipod_pid(uint16_t pid) {
    if (is_classic_mass_storage_ipod_pid(pid)) return true;
    if (pid >= 0x1291 && pid <= 0x12ab) return true;
    return false;
}

static void print_json_escaped(const char *s) {
    putchar('"');
    if (s) {
        for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
            switch (*p) {
                case '"':  fputs("\\\"", stdout); break;
                case '\\': fputs("\\\\", stdout); break;
                case '\b': fputs("\\b", stdout); break;
                case '\f': fputs("\\f", stdout); break;
                case '\n': fputs("\\n", stdout); break;
                case '\r': fputs("\\r", stdout); break;
                case '\t': fputs("\\t", stdout); break;
                default:
                    if (*p < 0x20) {
                        printf("\\u%04x", *p);
                    } else {
                        putchar(*p);
                    }
            }
        }
    }
    putchar('"');
}

static char *read_sysinfo_xml_from_handle(libusb_device_handle *handle, size_t *out_len) {
    GString *xml = g_string_sized_new(0x8000);
    unsigned char buf[0x1000];
    for (uint16_t idx = 0; idx < 128; idx++) {
        int n = libusb_control_transfer(
            handle,
            LIBUSB_ENDPOINT_IN | LIBUSB_REQUEST_TYPE_VENDOR | LIBUSB_RECIPIENT_DEVICE,
            0x40,
            0x02,
            idx,
            buf,
            sizeof(buf),
            1800
        );
        if (n < 0) {
            if (xml->len == 0) {
                g_string_free(xml, TRUE);
                return NULL;
            }
            break;
        }
        if (n == 0) break;
        g_string_append_len(xml, (const gchar *)buf, (gssize)n);
        if (n < (int)sizeof(buf)) break;
    }
    if (xml->len == 0) {
        g_string_free(xml, TRUE);
        return NULL;
    }
    if (out_len) *out_len = xml->len;
    return g_string_free(xml, FALSE);
}

static char *plist_copy_string(plist_t root, const char *key) {
    if (!root) return NULL;
    plist_t node = plist_dict_get_item(root, key);
    if (!node || plist_get_node_type(node) != PLIST_STRING) return NULL;
    char *val = NULL;
    plist_get_string_val(node, &val);
    return val;
}

static int64_t plist_get_int_or(plist_t root, const char *key, int64_t fallback) {
    if (!root) return fallback;
    plist_t node = plist_dict_get_item(root, key);
    if (!node || plist_get_node_type(node) != PLIST_UINT) return fallback;
    uint64_t val = 0;
    plist_get_uint_val(node, &val);
    return (int64_t)val;
}

/* 尝试从已接入的 USB iPod 读取 SysInfoExtended 并写入真实挂载盘 (/Volumes/...) 的 iPod_Control/Device/ */
static void bootstrap_sysinfo_on_mount(const char *mount_path) {
    if (!mount_path || strncmp(mount_path, "/Volumes/", 9) != 0) return;

    gchar *device_dir = g_build_filename(mount_path, "iPod_Control", "Device", NULL);
    g_mkdir_with_parents(device_dir, 0755);

    gchar *ext_path = g_build_filename(device_dir, "SysInfoExtended", NULL);
    gchar *sysinfo_path = g_build_filename(device_dir, "SysInfo", NULL);

    bool need_ext = !g_file_test(ext_path, G_FILE_TEST_EXISTS);
    bool need_guid = true;
    if (g_file_test(sysinfo_path, G_FILE_TEST_EXISTS)) {
        gchar *contents = NULL;
        if (g_file_get_contents(sysinfo_path, &contents, NULL, NULL) && contents) {
            if (g_strstr_len(contents, -1, "FirewireGuid:") != NULL) {
                need_guid = false;
            }
            g_free(contents);
        }
    }

    if (!need_ext && !need_guid) {
        g_free(device_dir);
        g_free(ext_path);
        g_free(sysinfo_path);
        return;
    }

    libusb_context *ctx = NULL;
    if (libusb_init(&ctx) != 0) {
        g_free(device_dir);
        g_free(ext_path);
        g_free(sysinfo_path);
        return;
    }

    libusb_device **list = NULL;
    ssize_t cnt = libusb_get_device_list(ctx, &list);
    for (ssize_t i = 0; i < cnt; i++) {
        struct libusb_device_descriptor desc;
        if (libusb_get_device_descriptor(list[i], &desc) != 0) continue;
        if (desc.idVendor != APPLE_VID || !is_apple_ipod_pid(desc.idProduct)) continue;

        libusb_device_handle *h = NULL;
        if (libusb_open(list[i], &h) != 0 || !h) continue;

        char usb_serial[128] = {0};
        if (desc.iSerialNumber > 0) {
            libusb_get_string_descriptor_ascii(h, desc.iSerialNumber, (unsigned char *)usb_serial, sizeof(usb_serial) - 1);
        }

        size_t xml_len = 0;
        char *xml = read_sysinfo_xml_from_handle(h, &xml_len);
        char *fw_guid = NULL;

        if (xml && xml_len > 0) {
            if (need_ext) {
                g_file_set_contents(ext_path, xml, (gssize)xml_len, NULL);
            }
            plist_t root = NULL;
            plist_from_xml(xml, (uint32_t)xml_len, &root);
            if (root) {
                fw_guid = plist_copy_string(root, "FireWireGUID");
                plist_free(root);
            }
            g_free(xml);
        }

        const char *guid_to_write = (fw_guid && fw_guid[0]) ? fw_guid : (usb_serial[0] ? usb_serial : NULL);
        if (need_guid && guid_to_write) {
            gchar *existing = NULL;
            g_file_get_contents(sysinfo_path, &existing, NULL, NULL);
            GString *updated = g_string_new(existing ? existing : "");
            if (updated->len > 0 && updated->str[updated->len - 1] != '\n') {
                g_string_append_c(updated, '\n');
            }
            g_string_append_printf(updated, "FirewireGuid: 0x%s\n", guid_to_write);
            g_file_set_contents(sysinfo_path, updated->str, (gssize)updated->len, NULL);
            g_string_free(updated, TRUE);
            g_free(existing);
        }

        if (fw_guid) free(fw_guid);
        libusb_close(h);
        break;
    }

    if (list) libusb_free_device_list(list, 1);
    libusb_exit(ctx);
    g_free(device_dir);
    g_free(ext_path);
    g_free(sysinfo_path);
}

/* ==================== 子命令 1: usb-probe ==================== */
static int cmd_usb_probe(void) {
    libusb_context *ctx = NULL;
    if (libusb_init(&ctx) != 0) {
        fprintf(stderr, "libusb_init failed\n");
        return 1;
    }

    libusb_device **list = NULL;
    ssize_t cnt = libusb_get_device_list(ctx, &list);
    printf("[");
    bool first = true;

    for (ssize_t i = 0; i < cnt; i++) {
        struct libusb_device_descriptor desc;
        if (libusb_get_device_descriptor(list[i], &desc) != 0) continue;
        if (desc.idVendor != APPLE_VID || !is_apple_ipod_pid(desc.idProduct)) continue;

        char usb_serial[128] = {0};
        char *serial_num = NULL;
        char *fw_guid = NULL;
        char *firmware_ver = NULL;
        char *vol_format = NULL;
        int64_t family_id = -1;
        int64_t updater_family_id = -1;
        gchar *xml_saved_path = NULL;

        libusb_device_handle *h = NULL;
        if (libusb_open(list[i], &h) == 0 && h) {
            if (desc.iSerialNumber > 0) {
                libusb_get_string_descriptor_ascii(h, desc.iSerialNumber, (unsigned char *)usb_serial, sizeof(usb_serial) - 1);
            }
            size_t xml_len = 0;
            char *xml = read_sysinfo_xml_from_handle(h, &xml_len);
            if (xml && xml_len > 0) {
                plist_t root = NULL;
                plist_from_xml(xml, (uint32_t)xml_len, &root);
                if (root) {
                    serial_num = plist_copy_string(root, "SerialNumber");
                    fw_guid = plist_copy_string(root, "FireWireGUID");
                    firmware_ver = plist_copy_string(root, "VisibleBuildID");
                    vol_format = plist_copy_string(root, "VolumeFormat");
                    family_id = plist_get_int_or(root, "FamilyID", -1);
                    updater_family_id = plist_get_int_or(root, "UpdaterFamilyID", -1);
                    plist_free(root);
                }
                const char *id_tag = (fw_guid && fw_guid[0]) ? fw_guid : (usb_serial[0] ? usb_serial : "ipod");
                xml_saved_path = g_strdup_printf("/tmp/ipodtune-sysinfo-%s.xml", id_tag);
                g_file_set_contents(xml_saved_path, xml, (gssize)xml_len, NULL);
                g_free(xml);
            }
            libusb_close(h);
        }

        if (!first) printf(",");
        first = false;

        printf("{");
        printf("\"usbProductId\":%u,", (unsigned int)desc.idProduct);
        printf("\"usbSerial\":"); print_json_escaped(usb_serial); printf(",");
        printf("\"serialNumber\":"); print_json_escaped(serial_num ? serial_num : ""); printf(",");
        printf("\"firewireGuid\":"); print_json_escaped(fw_guid ? fw_guid : usb_serial); printf(",");
        printf("\"firmwareVersion\":"); print_json_escaped(firmware_ver ? firmware_ver : ""); printf(",");
        printf("\"volumeFormat\":"); print_json_escaped(vol_format ? vol_format : ""); printf(",");
        printf("\"familyId\":%lld,", (long long)family_id);
        printf("\"updaterFamilyId\":%lld,", (long long)updater_family_id);
        printf("\"sysInfoXmlPath\":"); print_json_escaped(xml_saved_path ? xml_saved_path : "");
        printf("}");

        if (serial_num) free(serial_num);
        if (fw_guid) free(fw_guid);
        if (firmware_ver) free(firmware_ver);
        if (vol_format) free(vol_format);
        if (xml_saved_path) g_free(xml_saved_path);
    }

    printf("]\n");
    if (list) libusb_free_device_list(list, 1);
    libusb_exit(ctx);
    return 0;
}

/* ==================== 子命令 2: usb-remount ==================== */
static bool read_ioreg_int_prop(io_service_t service, CFStringRef key, int *out_val) {
    CFTypeRef ref = IORegistryEntryCreateCFProperty(service, key, kCFAllocatorDefault, 0);
    if (!ref) return false;
    bool ok = false;
    if (CFGetTypeID(ref) == CFNumberGetTypeID()) {
        ok = CFNumberGetValue((CFNumberRef)ref, kCFNumberIntType, out_val);
    }
    CFRelease(ref);
    return ok;
}

static bool try_iokit_reenumerate_class(const char *class_name, int target_pid) {
    CFMutableDictionaryRef matching = IOServiceMatching(class_name);
    if (!matching) return false;

    io_iterator_t iter = IO_OBJECT_NULL;
    kern_return_t kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter);
    if (kr != KERN_SUCCESS || iter == IO_OBJECT_NULL) {
        return false;
    }

    bool reenumerated = false;
    io_service_t usb_dev = IO_OBJECT_NULL;
    while ((usb_dev = IOIteratorNext(iter)) != IO_OBJECT_NULL) {
        int vid = 0, pid = 0;
        bool has_vid = read_ioreg_int_prop(usb_dev, CFSTR("idVendor"), &vid);
        bool has_pid = read_ioreg_int_prop(usb_dev, CFSTR("idProduct"), &pid);

        if (has_vid && has_pid && vid == APPLE_VID && is_classic_mass_storage_ipod_pid((uint16_t)pid)) {
            if (target_pid <= 0 || pid == target_pid) {
                IOCFPlugInInterface **plugIn = NULL;
                SInt32 score = 0;
                kr = IOCreatePlugInInterfaceForService(
                    usb_dev,
                    kIOUSBDeviceUserClientTypeID,
                    kIOCFPlugInInterfaceID,
                    &plugIn,
                    &score
                );
                if (kr == KERN_SUCCESS && plugIn != NULL) {
                    IOUSBDeviceInterface320 **dev320 = NULL;
                    HRESULT hr = (*plugIn)->QueryInterface(
                        plugIn,
                        CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID320),
                        (LPVOID *)&dev320
                    );
                    if (hr == S_OK && dev320 != NULL) {
                        IOReturn openRes = (*dev320)->USBDeviceOpenSeize(dev320);
                        if (openRes != kIOReturnSuccess) {
                            openRes = (*dev320)->USBDeviceOpen(dev320);
                        }
                        if (openRes == kIOReturnSuccess) {
                            IOReturn reRes = (*dev320)->USBDeviceReEnumerate(dev320, 0);
                            (*dev320)->USBDeviceClose(dev320);
                            if (reRes == kIOReturnSuccess || reRes == kIOReturnNoDevice) {
                                reenumerated = true;
                            }
                        }
                        (*dev320)->Release(dev320);
                    } else {
                        IOUSBDeviceInterface187 **dev187 = NULL;
                        hr = (*plugIn)->QueryInterface(
                            plugIn,
                            CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID187),
                            (LPVOID *)&dev187
                        );
                        if (hr == S_OK && dev187 != NULL) {
                            IOReturn openRes = (*dev187)->USBDeviceOpenSeize(dev187);
                            if (openRes != kIOReturnSuccess) {
                                openRes = (*dev187)->USBDeviceOpen(dev187);
                            }
                            if (openRes == kIOReturnSuccess) {
                                IOReturn reRes = (*dev187)->USBDeviceReEnumerate(dev187, 0);
                                (*dev187)->USBDeviceClose(dev187);
                                if (reRes == kIOReturnSuccess || reRes == kIOReturnNoDevice) {
                                    reenumerated = true;
                                }
                            }
                            (*dev187)->Release(dev187);
                        }
                    }
                    IODestroyPlugInInterface(plugIn);
                }
            }
        }
        IOObjectRelease(usb_dev);
        if (reenumerated) break;
    }

    IOObjectRelease(iter);
    return reenumerated;
}

static int cmd_usb_remount(int target_pid) {
    /* 优先使用 macOS 原生 IOKit USBDeviceOpenSeize + USBDeviceReEnumerate 强制内核重新检出块设备 */
    if (try_iokit_reenumerate_class("IOUSBHostDevice", target_pid) ||
        try_iokit_reenumerate_class(kIOUSBDeviceClassName, target_pid)) {
        printf("{\"ok\":true,\"method\":\"iokit-reenumerate\"}\n");
        return 0;
    }

    /* 兜底：使用 libusb_reset_device */
    libusb_context *ctx = NULL;
    if (libusb_init(&ctx) != 0) {
        fprintf(stderr, "libusb_init failed\n");
        return 1;
    }

    libusb_device **list = NULL;
    ssize_t cnt = libusb_get_device_list(ctx, &list);
    bool reset_done = false;

    for (ssize_t i = 0; i < cnt; i++) {
        struct libusb_device_descriptor desc;
        if (libusb_get_device_descriptor(list[i], &desc) != 0) continue;
        if (desc.idVendor != APPLE_VID || !is_classic_mass_storage_ipod_pid(desc.idProduct)) continue;
        if (target_pid > 0 && desc.idProduct != (uint16_t)target_pid) continue;

        libusb_device_handle *h = NULL;
        if (libusb_open(list[i], &h) == 0 && h) {
            int r = libusb_reset_device(h);
            libusb_close(h);
            if (r == 0 || r == LIBUSB_ERROR_NOT_FOUND) {
                reset_done = true;
                break;
            }
        }
    }

    if (list) libusb_free_device_list(list, 1);
    libusb_exit(ctx);

    printf("{\"ok\":%s,\"method\":\"libusb-reset\"}\n", reset_done ? "true" : "false");
    return reset_done ? 0 : 1;
}

/* ==================== 子命令 3: list ==================== */
static int cmd_list(const char *mount_path, const char *art_cache_dir) {
    if (!mount_path) {
        fprintf(stderr, "Missing --mount\n");
        return 1;
    }

    bootstrap_sysinfo_on_mount(mount_path);
    if (art_cache_dir && art_cache_dir[0]) {
        g_mkdir_with_parents(art_cache_dir, 0755);
    }

    GError *err = NULL;
    Itdb_iTunesDB *itdb = itdb_parse(mount_path, &err);
    Itdb_Device *dev = NULL;
    bool owned_dev = false;

    if (!itdb) {
        if (err) {
            g_clear_error(&err);
        }
        dev = itdb_device_new();
        itdb_device_set_mountpoint(dev, mount_path);
        owned_dev = true;
    } else {
        dev = itdb->device;
    }

    bootstrap_hashinfo_on_mount(mount_path, dev);

    const Itdb_IpodInfo *info = dev ? itdb_device_get_ipod_info(dev) : NULL;
    const char *gen_str = info ? itdb_info_get_ipod_generation_string(info->ipod_generation) : "Unknown";
    const char *model_str = info ? itdb_info_get_ipod_model_name_string(info->ipod_model) : "iPod";
    const char *model_num = (info && info->model_number) ? info->model_number : "";
    double cap_gb = info ? info->capacity : 0.0;
    int gen_enum = info ? (int)info->ipod_generation : 0;
    gboolean supports_art = dev ? itdb_device_supports_artwork(dev) : FALSE;
    ItdbChecksumType checksum = dev ? itdb_device_get_checksum_type(dev) : ITDB_CHECKSUM_NONE;

    gchar *hashinfo_path = g_build_filename(mount_path, "iPod_Control", "Device", "HashInfo", NULL);
    bool has_hashinfo = g_file_test(hashinfo_path, G_FILE_TEST_EXISTS);
    g_free(hashinfo_path);

    bool can_write = true;
    if (checksum == ITDB_CHECKSUM_HASH72 && !has_hashinfo) {
        can_write = false;
    } else if (checksum == ITDB_CHECKSUM_HASHAB) {
        can_write = false;
    }

    const char *sys_serial = dev ? itdb_device_get_sysinfo(dev, "SerialNumber") : NULL;
    const char *sys_guid = dev ? itdb_device_get_sysinfo(dev, "FirewireGuid") : NULL;
    const char *sys_fw = dev ? itdb_device_get_sysinfo(dev, "VisibleBuildID") : NULL;

    printf("{\"device\":{");
    printf("\"generationEnum\":%d,", gen_enum);
    printf("\"generationName\":"); print_json_escaped(gen_str ? gen_str : ""); printf(",");
    printf("\"modelName\":"); print_json_escaped(model_str ? model_str : ""); printf(",");
    printf("\"modelNumber\":"); print_json_escaped(model_num); printf(",");
    printf("\"capacityGB\":%.2f,", cap_gb);
    printf("\"supportsArtwork\":%s,", supports_art ? "true" : "false");
    printf("\"checksumType\":%d,", (int)checksum);
    printf("\"canWriteDatabase\":%s,", can_write ? "true" : "false");
    printf("\"serialNumber\":"); print_json_escaped(sys_serial ? sys_serial : ""); printf(",");
    printf("\"firewireGuid\":"); print_json_escaped(sys_guid ? sys_guid : ""); printf(",");
    printf("\"firmwareVersion\":"); print_json_escaped(sys_fw ? sys_fw : "");
    printf("},\"tracks\":[");

    bool first = true;
    if (itdb) {
        for (GList *l = itdb->tracks; l != NULL; l = l->next) {
            Itdb_Track *tr = (Itdb_Track *)l->data;
            if (!tr) continue;

            gchar *audio_path = itdb_filename_on_ipod(tr);
            gchar *art_path = NULL;

            if (art_cache_dir && art_cache_dir[0] && itdb_track_has_thumbnails(tr)) {
                uint64_t art_key = tr->mhii_link ? (uint64_t)tr->mhii_link : (uint64_t)tr->id;
                gchar *candidate = g_strdup_printf("%s/art_%llu.jpg", art_cache_dir, (unsigned long long)art_key);
                if (!g_file_test(candidate, G_FILE_TEST_EXISTS)) {
                    GdkPixbuf *pb = (GdkPixbuf *)itdb_track_get_thumbnail(tr, 240, 240);
                    if (pb) {
                        if (gdk_pixbuf_save(pb, candidate, "jpeg", NULL, "quality", "88", NULL)) {
                            art_path = candidate;
                        } else {
                            g_free(candidate);
                        }
                        g_object_unref(pb);
                    } else {
                        g_free(candidate);
                    }
                } else {
                    art_path = candidate;
                }
            }

            if (!first) printf(",");
            first = false;

            char dbid_str[32];
            snprintf(dbid_str, sizeof(dbid_str), "%llu", (unsigned long long)tr->dbid);

            const char *resolved_artist = (tr->artist && tr->artist[0]) ? tr->artist
                : ((tr->albumartist && tr->albumartist[0]) ? tr->albumartist
                : ((tr->composer && tr->composer[0]) ? tr->composer : ""));

            printf("{");
            printf("\"id\":%u,", (unsigned int)tr->id);
            printf("\"dbid\":"); print_json_escaped(dbid_str); printf(",");
            printf("\"title\":"); print_json_escaped(tr->title ? tr->title : ""); printf(",");
            printf("\"artist\":"); print_json_escaped(resolved_artist); printf(",");
            printf("\"album\":"); print_json_escaped(tr->album ? tr->album : ""); printf(",");
            printf("\"genre\":"); print_json_escaped(tr->genre ? tr->genre : ""); printf(",");
            printf("\"filetype\":"); print_json_escaped(tr->filetype ? tr->filetype : ""); printf(",");
            printf("\"durationMs\":%d,", tr->tracklen);
            printf("\"bitrate\":%d,", tr->bitrate);
            printf("\"samplerate\":%u,", (unsigned int)tr->samplerate);
            printf("\"sizeBytes\":%d,", tr->size);
            printf("\"trackNr\":%d,", tr->track_nr);
            printf("\"year\":%d,", tr->year);
            printf("\"audioPath\":"); print_json_escaped(audio_path ? audio_path : ""); printf(",");
            printf("\"artworkPath\":"); print_json_escaped(art_path ? art_path : ""); printf(",");
            printf("\"bookmarkTimeMs\":%u,", (unsigned int)tr->bookmark_time);
            printf("\"rememberPlaybackPosition\":%s", tr->remember_playback_position ? "true" : "false");
            printf("}");

            g_free(audio_path);
            g_free(art_path);
        }

        printf("],\"playlists\":[");
        bool first_pl = true;
        for (GList *pl_node = itdb->playlists; pl_node != NULL; pl_node = pl_node->next) {
            Itdb_Playlist *pl = (Itdb_Playlist *)pl_node->data;
            if (!pl || itdb_playlist_is_mpl(pl)) continue;
            if (!first_pl) printf(",");
            first_pl = false;
            int cnt = itdb_playlist_tracks_number(pl);
            printf("{\"name\":");
            print_json_escaped(pl->name ? pl->name : "");
            printf(",\"trackCount\":%d}", cnt);
        }
        printf("]}\n");
        itdb_free(itdb);
        return 0;
    } else if (owned_dev && dev) {
        itdb_device_free(dev);
    }

    printf("],\"playlists\":[]}\n");
    return 0;
}

/* 备份现有数据库文件，防止意外损坏 */
static void backup_existing_databases(const char *mount_path, const char *backup_root) {
    if (!mount_path || !backup_root || !backup_root[0]) return;
    time_t now = time(NULL);
    gchar *stamp_dir = g_strdup_printf("%s/backup_%ld", backup_root, (long)now);
    g_mkdir_with_parents(stamp_dir, 0755);

    const char *names[] = { "iTunesCDB", "iTunesDB", "iTunesSD", NULL };
    for (int i = 0; names[i] != NULL; i++) {
        gchar *src = g_build_filename(mount_path, "iPod_Control", "iTunes", names[i], NULL);
        if (g_file_test(src, G_FILE_TEST_EXISTS)) {
            gchar *contents = NULL;
            gsize len = 0;
            if (g_file_get_contents(src, &contents, &len, NULL)) {
                gchar *dst = g_build_filename(stamp_dir, names[i], NULL);
                g_file_set_contents(dst, contents, (gssize)len, NULL);
                g_free(dst);
                g_free(contents);
            }
        }
        g_free(src);
    }
    g_free(stamp_dir);
}

/* ==================== 子命令 4: import ==================== */
static int cmd_import(const char *mount_path, const char *spec_path, const char *backup_dir) {
    if (!mount_path || !spec_path) {
        fprintf(stderr, "Missing --mount or --spec\n");
        return 1;
    }

    bootstrap_sysinfo_on_mount(mount_path);
    backup_existing_databases(mount_path, backup_dir);

    GKeyFile *kf = g_key_file_new();
    GError *err = NULL;
    if (!g_key_file_load_from_file(kf, spec_path, G_KEY_FILE_NONE, &err)) {
        fprintf(stderr, "Failed to read spec file: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_key_file_free(kf);
        return 1;
    }

    gsize group_count = 0;
    gchar **groups = g_key_file_get_groups(kf, &group_count);
    if (group_count == 0) {
        g_strfreev(groups);
        g_key_file_free(kf);
        printf("RESULT_OK 0\n");
        return 0;
    }

    Itdb_iTunesDB *itdb = itdb_parse(mount_path, &err);
    if (!itdb) {
        if (err) g_clear_error(&err);
        Itdb_Device *probe_dev = itdb_device_new();
        itdb_device_set_mountpoint(probe_dev, mount_path);
        ItdbChecksumType cs = itdb_device_get_checksum_type(probe_dev);
        itdb_device_free(probe_dev);

        if (cs == ITDB_CHECKSUM_HASH72) {
            fprintf(stderr, "该 iPod nano 5G 尚未初始化签名种子，请先在 macOS 访达中同步任意 1 首歌曲以生成初始签名，之后即可永久使用 iPodTune 直传。\n");
            g_strfreev(groups);
            g_key_file_free(kf);
            return 2;
        }
        if (!itdb_init_ipod(mount_path, NULL, "iPod", &err)) {
            fprintf(stderr, "初始化 iPod 数据库失败: %s\n", err ? err->message : "unknown");
            if (err) g_error_free(err);
            g_strfreev(groups);
            g_key_file_free(kf);
            return 1;
        }
        itdb = itdb_parse(mount_path, &err);
        if (!itdb) {
            fprintf(stderr, "读取 iPod 数据库失败: %s\n", err ? err->message : "unknown");
            if (err) g_error_free(err);
            g_strfreev(groups);
            g_key_file_free(kf);
            return 1;
        }
    }

    bootstrap_hashinfo_on_mount(mount_path, itdb->device);

    Itdb_Playlist *mpl = itdb_playlist_mpl(itdb);
    if (!mpl) {
        mpl = itdb_playlist_new("iPod", FALSE);
        itdb_playlist_set_mpl(mpl);
        itdb_playlist_add(itdb, mpl, -1);
    }

    gboolean supports_art = itdb_device_supports_artwork(itdb->device);
    itdb_start_sync(itdb);

    int imported = 0;
    for (gsize i = 0; i < group_count; i++) {
        const gchar *g = groups[i];
        gchar *audio_path = g_key_file_get_string(kf, g, "audio_path", NULL);
        if (!audio_path || !g_file_test(audio_path, G_FILE_TEST_EXISTS)) {
            fprintf(stderr, "待导入音频文件不存在: %s\n", audio_path ? audio_path : "(null)");
            g_free(audio_path);
            itdb_stop_sync(itdb);
            itdb_free(itdb);
            g_strfreev(groups);
            g_key_file_free(kf);
            return 1;
        }

        Itdb_Track *tr = itdb_track_new();
        tr->mediatype = ITDB_MEDIATYPE_AUDIO;
        tr->title = g_key_file_get_string(kf, g, "title", NULL);
        tr->artist = g_key_file_get_string(kf, g, "artist", NULL);
        tr->album = g_key_file_get_string(kf, g, "album", NULL);
        tr->albumartist = g_key_file_get_string(kf, g, "album_artist", NULL);
        tr->genre = g_key_file_get_string(kf, g, "genre", NULL);
        tr->filetype = g_key_file_get_string(kf, g, "filetype", NULL);

        tr->tracklen = g_key_file_get_integer(kf, g, "duration_ms", NULL);
        tr->bitrate = g_key_file_get_integer(kf, g, "bitrate", NULL);
        tr->samplerate = (guint16)g_key_file_get_integer(kf, g, "samplerate", NULL);
        tr->size = g_key_file_get_integer(kf, g, "size_bytes", NULL);
        tr->track_nr = g_key_file_get_integer(kf, g, "track_nr", NULL);
        tr->cd_nr = g_key_file_get_integer(kf, g, "cd_nr", NULL);
        tr->year = g_key_file_get_integer(kf, g, "year", NULL);
        tr->time_added = time(NULL);
        tr->time_modified = tr->time_added;

        gchar *art_path = g_key_file_get_string(kf, g, "artwork_path", NULL);
        if (supports_art && art_path && art_path[0] && g_file_test(art_path, G_FILE_TEST_EXISTS)) {
            itdb_track_set_thumbnails(tr, art_path);
        }
        g_free(art_path);

        itdb_track_add(itdb, tr, -1);
        itdb_playlist_add_track(mpl, tr, -1);

        if (!itdb_cp_track_to_ipod(tr, audio_path, &err)) {
            fprintf(stderr, "拷贝音频到 iPod 失败 (%s): %s\n", audio_path, err ? err->message : "unknown");
            if (err) g_error_free(err);
            g_free(audio_path);
            itdb_stop_sync(itdb);
            itdb_free(itdb);
            g_strfreev(groups);
            g_key_file_free(kf);
            return 1;
        }
        g_free(audio_path);
        imported++;
        printf("PROGRESS %d %zu\n", imported, group_count);
        fflush(stdout);
    }

    if (!itdb_write(itdb, &err)) {
        fprintf(stderr, "写入 iPod 数据库失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        itdb_stop_sync(itdb);
        itdb_free(itdb);
        g_strfreev(groups);
        g_key_file_free(kf);
        return 1;
    }

    const Itdb_IpodInfo *info = itdb_device_get_ipod_info(itdb->device);
    if (info && (info->ipod_generation == ITDB_IPOD_GENERATION_SHUFFLE_1 ||
                 info->ipod_generation == ITDB_IPOD_GENERATION_SHUFFLE_2 ||
                 info->ipod_generation == ITDB_IPOD_GENERATION_SHUFFLE_3 ||
                 info->ipod_generation == ITDB_IPOD_GENERATION_SHUFFLE_4)) {
        itdb_shuffle_write(itdb, &err);
        if (err) g_clear_error(&err);
    }

    itdb_stop_sync(itdb);
    itdb_free(itdb);
    g_strfreev(groups);
    g_key_file_free(kf);
    sync();

    printf("RESULT_OK %d\n", imported);
    fflush(stdout);
    return 0;
}

/* ==================== 子命令 5: repair-tags ==================== */
static int cmd_repair_tags(const char *mount_path, const char *spec_path, const char *backup_dir) {
    if (!mount_path || !spec_path) {
        fprintf(stderr, "Missing --mount or --spec\n");
        return 1;
    }

    bootstrap_sysinfo_on_mount(mount_path);
    backup_existing_databases(mount_path, backup_dir);

    GKeyFile *kf = g_key_file_new();
    GError *err = NULL;
    if (!g_key_file_load_from_file(kf, spec_path, G_KEY_FILE_NONE, &err)) {
        fprintf(stderr, "读取修复清单失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_key_file_free(kf);
        return 1;
    }

    GHashTable *by_dbid = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
    gsize group_count = 0;
    gchar **groups = g_key_file_get_groups(kf, &group_count);
    for (gsize i = 0; i < group_count; i++) {
        gchar *dbid = g_key_file_get_string(kf, groups[i], "dbid", NULL);
        if (dbid && dbid[0]) {
            g_hash_table_insert(by_dbid, dbid, g_strdup(groups[i]));
        } else {
            g_free(dbid);
        }
    }

    Itdb_iTunesDB *itdb = itdb_parse(mount_path, &err);
    if (!itdb) {
        fprintf(stderr, "解析 iPod 数据库失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_hash_table_destroy(by_dbid);
        g_strfreev(groups);
        g_key_file_free(kf);
        return 1;
    }

    bootstrap_hashinfo_on_mount(mount_path, itdb->device);

    int repaired = 0;
    for (GList *l = itdb->tracks; l != NULL; l = l->next) {
        Itdb_Track *tr = (Itdb_Track *)l->data;
        if (!tr) continue;
        char dbid_str[32];
        snprintf(dbid_str, sizeof(dbid_str), "%llu", (unsigned long long)tr->dbid);
        const gchar *grp = (const gchar *)g_hash_table_lookup(by_dbid, dbid_str);
        if (!grp) continue;

        bool changed = false;
        gchar *artist = g_key_file_get_string(kf, grp, "artist", NULL);
        if (artist && artist[0]) {
            g_free(tr->artist);
            tr->artist = g_strdup(artist);
            if (!tr->albumartist || !tr->albumartist[0]) {
                g_free(tr->albumartist);
                tr->albumartist = g_strdup(artist);
            }
            changed = true;
        }
        g_free(artist);

        gchar *album = g_key_file_get_string(kf, grp, "album", NULL);
        if (album && album[0]) {
            g_free(tr->album);
            tr->album = g_strdup(album);
            changed = true;
        }
        g_free(album);

        gchar *genre = g_key_file_get_string(kf, grp, "genre", NULL);
        if (genre && genre[0] && (!tr->genre || !tr->genre[0])) {
            g_free(tr->genre);
            tr->genre = g_strdup(genre);
            changed = true;
        }
        g_free(genre);

        if (changed) {
            tr->time_modified = time(NULL);
            repaired++;
        }
    }

    if (repaired > 0) {
        itdb_start_sync(itdb);
        if (!itdb_write(itdb, &err)) {
            fprintf(stderr, "写回修复后的 iPod 数据库失败: %s\n", err ? err->message : "unknown");
            if (err) g_error_free(err);
            itdb_stop_sync(itdb);
            itdb_free(itdb);
            g_hash_table_destroy(by_dbid);
            g_strfreev(groups);
            g_key_file_free(kf);
            return 1;
        }
        itdb_stop_sync(itdb);
        sync();
    }

    itdb_free(itdb);
    g_hash_table_destroy(by_dbid);
    g_strfreev(groups);
    g_key_file_free(kf);
    printf("REPAIRED_OK %d\n", repaired);
    return 0;
}

/* ==================== 子命令 5.5: delete ==================== */
static int cmd_delete(const char *mount_path, const char *spec_path, const char *backup_dir) {
    if (!mount_path || !spec_path) {
        fprintf(stderr, "Missing --mount or --spec\n");
        return 1;
    }

    bootstrap_sysinfo_on_mount(mount_path);
    backup_existing_databases(mount_path, backup_dir);

    GKeyFile *kf = g_key_file_new();
    GError *err = NULL;
    if (!g_key_file_load_from_file(kf, spec_path, G_KEY_FILE_NONE, &err)) {
        fprintf(stderr, "读取删除清单失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_key_file_free(kf);
        return 1;
    }

    GHashTable *target_dbids = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, NULL);
    GHashTable *target_tids = g_hash_table_new(g_direct_hash, g_direct_equal);

    gsize group_count = 0;
    gchar **groups = g_key_file_get_groups(kf, &group_count);
    for (gsize i = 0; i < group_count; i++) {
        gchar *dbid = g_key_file_get_string(kf, groups[i], "dbid", NULL);
        if (dbid && dbid[0] && strcmp(dbid, "0") != 0) {
            g_hash_table_add(target_dbids, dbid);
        } else {
            g_free(dbid);
        }
        gint tid = g_key_file_get_integer(kf, groups[i], "track_id", NULL);
        if (tid > 0) {
            g_hash_table_add(target_tids, GINT_TO_POINTER(tid));
        }
    }

    Itdb_iTunesDB *itdb = itdb_parse(mount_path, &err);
    if (!itdb) {
        fprintf(stderr, "解析 iPod 数据库失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_hash_table_destroy(target_dbids);
        g_hash_table_destroy(target_tids);
        g_strfreev(groups);
        g_key_file_free(kf);
        return 1;
    }

    bootstrap_hashinfo_on_mount(mount_path, itdb->device);

    GPtrArray *to_delete = g_ptr_array_new();
    for (GList *l = itdb->tracks; l != NULL; l = l->next) {
        Itdb_Track *tr = (Itdb_Track *)l->data;
        if (!tr) continue;
        char dbid_str[32];
        snprintf(dbid_str, sizeof(dbid_str), "%llu", (unsigned long long)tr->dbid);
        gboolean match_dbid = (tr->dbid != 0) && g_hash_table_contains(target_dbids, dbid_str);
        gboolean match_tid = (tr->id > 0) && g_hash_table_contains(target_tids, GINT_TO_POINTER((gint)tr->id));
        if (match_dbid || match_tid) {
            g_ptr_array_add(to_delete, tr);
        }
    }

    GPtrArray *files_to_unlink = g_ptr_array_new_with_free_func(g_free);
    int deleted = 0;

    for (guint i = 0; i < to_delete->len; i++) {
        Itdb_Track *tr = (Itdb_Track *)g_ptr_array_index(to_delete, i);
        gchar *filepath = itdb_filename_on_ipod(tr);
        if (filepath && filepath[0]) {
            g_ptr_array_add(files_to_unlink, filepath);
        } else {
            g_free(filepath);
        }

        for (GList *pl_node = itdb->playlists; pl_node != NULL; pl_node = pl_node->next) {
            Itdb_Playlist *pl = (Itdb_Playlist *)pl_node->data;
            if (pl && itdb_playlist_contains_track(pl, tr)) {
                itdb_playlist_remove_track(pl, tr);
            }
        }
        itdb_track_remove(tr);
        deleted++;
    }

    if (deleted > 0) {
        itdb_start_sync(itdb);
        if (!itdb_write(itdb, &err)) {
            fprintf(stderr, "写回删除后的 iPod 数据库失败: %s\n", err ? err->message : "unknown");
            if (err) g_error_free(err);
            itdb_stop_sync(itdb);
            itdb_free(itdb);
            g_ptr_array_free(files_to_unlink, TRUE);
            g_ptr_array_free(to_delete, TRUE);
            g_hash_table_destroy(target_dbids);
            g_hash_table_destroy(target_tids);
            g_strfreev(groups);
            g_key_file_free(kf);
            return 1;
        }
        itdb_stop_sync(itdb);
        sync();

        for (guint i = 0; i < files_to_unlink->len; i++) {
            const gchar *path = (const gchar *)g_ptr_array_index(files_to_unlink, i);
            if (path) {
                unlink(path);
            }
        }
    }

    itdb_free(itdb);
    g_ptr_array_free(files_to_unlink, TRUE);
    g_ptr_array_free(to_delete, TRUE);
    g_hash_table_destroy(target_dbids);
    g_hash_table_destroy(target_tids);
    g_strfreev(groups);
    g_key_file_free(kf);
    printf("DELETED_OK %d\n", deleted);
    return 0;
}

/* ==================== 子命令 5.6: sync-progress ==================== */
static int cmd_sync_progress(const char *mount_path, const char *spec_path, const char *backup_dir) {
    if (!mount_path || !spec_path) {
        fprintf(stderr, "Missing --mount or --spec\n");
        return 1;
    }

    bootstrap_sysinfo_on_mount(mount_path);
    backup_existing_databases(mount_path, backup_dir);

    GKeyFile *kf = g_key_file_new();
    GError *err = NULL;
    if (!g_key_file_load_from_file(kf, spec_path, G_KEY_FILE_NONE, &err)) {
        fprintf(stderr, "读取进度同步配置失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_key_file_free(kf);
        return 1;
    }

    gchar *dbid = g_key_file_get_string(kf, "progress", "dbid", NULL);
    gint tid = g_key_file_get_integer(kf, "progress", "track_id", NULL);
    guint64 bookmark_ms = (guint64)g_key_file_get_int64(kf, "progress", "bookmark_ms", NULL);
    gchar *playlist_name = g_key_file_get_string(kf, "progress", "playlist_name", NULL);
    if (!playlist_name || !playlist_name[0]) {
        g_free(playlist_name);
        playlist_name = g_strdup("继续播放");
    }
    gboolean clear_previous = TRUE;
    if (g_key_file_has_key(kf, "progress", "clear_previous", NULL)) {
        clear_previous = g_key_file_get_boolean(kf, "progress", "clear_previous", NULL);
    }

    Itdb_iTunesDB *itdb = itdb_parse(mount_path, &err);
    if (!itdb) {
        fprintf(stderr, "解析 iPod 数据库失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        g_free(dbid);
        g_free(playlist_name);
        g_key_file_free(kf);
        return 1;
    }

    bootstrap_hashinfo_on_mount(mount_path, itdb->device);

    Itdb_Track *target = NULL;
    for (GList *l = itdb->tracks; l != NULL; l = l->next) {
        Itdb_Track *tr = (Itdb_Track *)l->data;
        if (!tr) continue;
        char dbid_str[32];
        snprintf(dbid_str, sizeof(dbid_str), "%llu", (unsigned long long)tr->dbid);
        if (dbid && dbid[0] && strcmp(dbid, "0") != 0 && strcmp(dbid_str, dbid) == 0) {
            target = tr;
            break;
        }
        if (tid > 0 && (gint)tr->id == tid) {
            target = tr;
        }
    }

    if (!target) {
        fprintf(stderr, "未在 iPod 数据库中找到目标歌曲\n");
        itdb_free(itdb);
        g_free(dbid);
        g_free(playlist_name);
        g_key_file_free(kf);
        return 1;
    }

    /* 查找同名「继续播放」普通播放列表；若存在则直接复用并清空旧曲目 */
    Itdb_Playlist *pl = NULL;
    for (GList *pl_node = itdb->playlists; pl_node != NULL; pl_node = pl_node->next) {
        Itdb_Playlist *candidate = (Itdb_Playlist *)pl_node->data;
        if (!candidate || itdb_playlist_is_mpl(candidate)) continue;
        if (candidate->name && strcmp(candidate->name, playlist_name) == 0) {
            pl = candidate;
            break;
        }
    }

    if (pl) {
        GList *existing = g_list_copy(pl->members);
        for (GList *m = existing; m != NULL; m = m->next) {
            Itdb_Track *old_tr = (Itdb_Track *)m->data;
            if (!old_tr) continue;
            itdb_playlist_remove_track(pl, old_tr);
            if (clear_previous && old_tr != target) {
                old_tr->bookmark_time = 0;
                old_tr->remember_playback_position = 0;
                old_tr->time_modified = time(NULL);
            }
        }
        g_list_free(existing);
    } else {
        pl = itdb_playlist_new(playlist_name, FALSE);
        itdb_playlist_add(itdb, pl, 1);
    }

    target->bookmark_time = (guint32)bookmark_ms;
    target->remember_playback_position = 1;
    target->time_played = time(NULL);
    target->time_modified = time(NULL);
    itdb_playlist_add_track(pl, target, -1);

    itdb_start_sync(itdb);
    if (!itdb_write(itdb, &err)) {
        fprintf(stderr, "写回播放进度到 iPod 数据库失败: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        itdb_stop_sync(itdb);
        itdb_free(itdb);
        g_free(dbid);
        g_free(playlist_name);
        g_key_file_free(kf);
        return 1;
    }
    itdb_stop_sync(itdb);
    sync();

    itdb_free(itdb);
    g_free(dbid);
    g_free(playlist_name);
    g_key_file_free(kf);
    printf("SYNC_PROGRESS_OK %llu\n", (unsigned long long)bookmark_ms);
    return 0;
}

/* ==================== 子命令 6: init-mock ==================== */
static int cmd_init_mock(const char *mount_path, const char *model_num, const char *name) {
    if (!mount_path) {
        fprintf(stderr, "Missing --mount\n");
        return 1;
    }
    g_mkdir_with_parents(mount_path, 0755);
    GError *err = NULL;
    if (!itdb_init_ipod(mount_path, model_num ? model_num : "MA147", name ? name : "MockIPod", &err)) {
        fprintf(stderr, "init-mock failed: %s\n", err ? err->message : "unknown");
        if (err) g_error_free(err);
        return 1;
    }
    printf("{\"ok\":true}\n");
    return 0;
}

/* 将 libgpod 内部的 g_print 警告统一重定向到 stderr，避免污染 stdout 的 JSON 输出 */
static void gprint_to_stderr(const gchar *string) {
    if (string) {
        fputs(string, stderr);
    }
}

int main(int argc, char **argv) {
    g_set_print_handler(gprint_to_stderr);
    if (argc < 2) {
        fprintf(stderr, "Usage: ipodtune-gpod <usb-probe|usb-remount|list|import|repair-tags|delete|sync-progress|init-mock> [options]\n");
        return 1;
    }

    const char *cmd = argv[1];
    if (strcmp(cmd, "usb-probe") == 0) {
        return cmd_usb_probe();
    } else if (strcmp(cmd, "usb-remount") == 0) {
        int pid = 0;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--pid") == 0) pid = atoi(argv[++i]);
        }
        return cmd_usb_remount(pid);
    } else if (strcmp(cmd, "list") == 0) {
        const char *mount_path = NULL;
        const char *art_cache = NULL;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--mount") == 0) mount_path = argv[++i];
            else if (strcmp(argv[i], "--art-cache") == 0) art_cache = argv[++i];
        }
        return cmd_list(mount_path, art_cache);
    } else if (strcmp(cmd, "import") == 0) {
        const char *mount_path = NULL;
        const char *spec_path = NULL;
        const char *backup_dir = NULL;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--mount") == 0) mount_path = argv[++i];
            else if (strcmp(argv[i], "--spec") == 0) spec_path = argv[++i];
            else if (strcmp(argv[i], "--backup-dir") == 0) backup_dir = argv[++i];
        }
        return cmd_import(mount_path, spec_path, backup_dir);
    } else if (strcmp(cmd, "repair-tags") == 0) {
        const char *mount_path = NULL;
        const char *spec_path = NULL;
        const char *backup_dir = NULL;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--mount") == 0) mount_path = argv[++i];
            else if (strcmp(argv[i], "--spec") == 0) spec_path = argv[++i];
            else if (strcmp(argv[i], "--backup-dir") == 0) backup_dir = argv[++i];
        }
        return cmd_repair_tags(mount_path, spec_path, backup_dir);
    } else if (strcmp(cmd, "delete") == 0) {
        const char *mount_path = NULL;
        const char *spec_path = NULL;
        const char *backup_dir = NULL;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--mount") == 0) mount_path = argv[++i];
            else if (strcmp(argv[i], "--spec") == 0) spec_path = argv[++i];
            else if (strcmp(argv[i], "--backup-dir") == 0) backup_dir = argv[++i];
        }
        return cmd_delete(mount_path, spec_path, backup_dir);
    } else if (strcmp(cmd, "sync-progress") == 0) {
        const char *mount_path = NULL;
        const char *spec_path = NULL;
        const char *backup_dir = NULL;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--mount") == 0) mount_path = argv[++i];
            else if (strcmp(argv[i], "--spec") == 0) spec_path = argv[++i];
            else if (strcmp(argv[i], "--backup-dir") == 0) backup_dir = argv[++i];
        }
        return cmd_sync_progress(mount_path, spec_path, backup_dir);
    } else if (strcmp(cmd, "init-mock") == 0) {
        const char *mount_path = NULL;
        const char *model_num = NULL;
        const char *name = NULL;
        for (int i = 2; i + 1 < argc; i++) {
            if (strcmp(argv[i], "--mount") == 0) mount_path = argv[++i];
            else if (strcmp(argv[i], "--model") == 0) model_num = argv[++i];
            else if (strcmp(argv[i], "--name") == 0) name = argv[++i];
        }
        return cmd_init_mock(mount_path, model_num, name);
    }

    fprintf(stderr, "Unknown command: %s\n", cmd);
    return 1;
}
