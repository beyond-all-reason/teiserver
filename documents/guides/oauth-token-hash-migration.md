# OAuth token hash migration

This compatibility release retains plaintext OAuth codes and tokens. Both old and new application versions continue to authenticate using the existing values. New writes also store hashes; a separate release is needed to authenticate using hashes and remove plaintext. Existing backups and WAL can also contain plaintext.

The migration only adds nullable columns. It waits at most five seconds for each database lock and rolls back if it cannot acquire one. The backfill starts after Oban starts, and is also scheduled daily at 02:15. It updates up to 500 rows per table per batch with a one-second pause, skipping locked rows and retrying them later. Each batch commits separately. Finding remaining rows can still scan the tables, so monitor database I/O, WAL, replication lag and the Oban job. Legacy nodes may create additional unhashed rows during a rolling deployment.

To roll back the application, stop the upgraded nodes and their workers, then deploy the previous release. Leave the extra columns in place. If the database migration is rolled back, stop upgraded nodes first; dropping the hash columns retains the plaintext values. Rolling forward again will restart the backfill.

Before a future cleanup release, retire all old nodes and transactions, complete the backfill, and verify that neither table has rows with a null selector or hash. That release must plan its own indexes, authentication cutover and rollback strategy; removing plaintext will end compatibility with this release.
