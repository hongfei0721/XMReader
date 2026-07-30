#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include "mobi.h"

static int validate_file(const char *path, bool expect_encrypted, bool expect_ncx) {
    FILE *file = fopen(path, "rb");
    if (!file) {
        fprintf(stderr, "cannot open %s\n", path);
        return 1;
    }
    MOBIData *document = mobi_init();
    if (!document) {
        fclose(file);
        return 1;
    }
    MOBI_RET status = mobi_load_file(document, file);
    fclose(file);
    if (status != MOBI_SUCCESS) {
        fprintf(stderr, "mobi_load_file(%s) failed: %d\n", path, status);
        mobi_free(document);
        return 1;
    }
    if (expect_encrypted) {
        bool encrypted = mobi_is_encrypted(document);
        mobi_free(document);
        if (!encrypted) {
            fprintf(stderr, "%s should be detected as encrypted\n", path);
            return 1;
        }
        printf("PASS encrypted rejection fixture: %s\n", path);
        return 0;
    }
    if (mobi_is_encrypted(document)) {
        fprintf(stderr, "%s unexpectedly reports encryption\n", path);
        mobi_free(document);
        return 1;
    }
    MOBIRawml *rawml = mobi_init_rawml(document);
    if (!rawml) {
        mobi_free(document);
        return 1;
    }
    status = mobi_parse_rawml(rawml, document);
    if (status != MOBI_SUCCESS) {
        fprintf(stderr, "mobi_parse_rawml(%s) failed: %d\n", path, status);
        mobi_free_rawml(rawml);
        mobi_free(document);
        return 1;
    }
    size_t markup_count = 0;
    size_t markup_bytes = 0;
    size_t ncx_count = 0;
    for (MOBIPart *part = rawml->markup; part; part = part->next) {
        if (part->type == T_HTML) {
            markup_count++;
            markup_bytes += part->size;
        }
    }
    for (MOBIPart *part = rawml->resources; part; part = part->next) {
        if (part->type == T_NCX) {
            ncx_count++;
        }
    }
    mobi_free_rawml(rawml);
    mobi_free(document);
    if (markup_count == 0 || markup_bytes == 0) {
        fprintf(stderr, "%s reconstructed no HTML markup\n", path);
        return 1;
    }
    if (expect_ncx && ncx_count == 0) {
        fprintf(stderr, "%s reconstructed no NCX resource\n", path);
        return 1;
    }
    printf("PASS %s: %zu HTML part(s), %zu bytes, %zu NCX part(s)\n",
           path, markup_count, markup_bytes, ncx_count);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s mobi-file [--expect-encrypted] [--expect-ncx]\n", argv[0]);
        return 2;
    }
    bool expect_encrypted = false;
    bool expect_ncx = false;
    for (int index = 2; index < argc; index++) {
        expect_encrypted |= strcmp(argv[index], "--expect-encrypted") == 0;
        expect_ncx |= strcmp(argv[index], "--expect-ncx") == 0;
    }
    return validate_file(argv[1], expect_encrypted, expect_ncx);
}
