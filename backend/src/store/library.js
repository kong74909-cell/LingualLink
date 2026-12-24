const bucket = 'lingualink-learn';

/** Deletes everything in one member's folder of a storage bucket. */
export async function emptyFolder(files, id) {
  // An empty name would mean the whole bucket.
  if (!/^[0-9a-f-]{36}$/i.test(id)) throw new Error('Not a member id.');
  for (;;) {
    const listed = await files.list(id,{limit:100});
    if (listed.error) throw listed.error;
    if (!listed.data.length) return;
    const removed = await files.remove(listed.data.map(item=>id+'/'+item.name));
    if (removed.error) throw removed.error;
    if (!removed.data.length) throw new Error('Could not delete the files of a member.');
  }
}

// Only the API service account reads these objects. Never use public avatar URLs.
export function libraryStore(supabase) {
  const storage = supabase.storage;
  const files = storage.from(bucket);
  async function available(create) {
    let {data,error} = await storage.getBucket(bucket);
    if (error && Number(error.statusCode) === 404) {
      if (!create) return false;
      const result = await storage.createBucket(bucket, {
        public:false, fileSizeLimit:2097152, allowedMimeTypes:['application/json'],
      });
      if (result.error && Number(result.error.statusCode) !== 409) throw result.error;
      ({data,error} = await storage.getBucket(bucket));
    }
    if (error) throw error;
    if (data.public !== false) throw new Error('Learn requires a private bucket.');
    return true;
  }

  return {
    async readLibrary(id, file='library.json') {
      const empty = file === 'contacts.json' ? {} : {words:[],done:[],notes:{}};
      if (!await available(false)) return empty;
      const listed = await files.list(id,{limit:1,search:file});
      if (listed.error) throw listed.error;
      if (!listed.data.some(item=>item.name===file)) return empty;
      const {data,error} = await files.download(id+'/'+file);
      if (error) throw error;
      const book = JSON.parse(await data.text());
      if (!book.nicknameHistory) {
        for (const call of book.history ?? []) call.partner = 'LinguaLink member';
      }
      delete book.nicknameHistory;
      return book;
    },
    async writeLibrary(id, book, file='library.json') {
      await available(true);
      const {error} = await files.upload(id+'/'+file,Buffer.from(JSON.stringify(file === 'contacts.json' ? book : {...book, nicknameHistory: true})),{
        contentType:'application/json', cacheControl:'0', upsert:true,
      });
      if (error) throw error;
    },
    async removeLibrary(id) {
      if (await available(false)) await emptyFolder(files,id);
    },
  };
}
